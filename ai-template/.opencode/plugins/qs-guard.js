/**
 * OpenCode plugin: before a tool runs, hand the call to the guard of the suite (the program that
 * Claude Code runs as its PreToolUse hook) and stop the call when the guard refuses it. The rules
 * live in that program only; this file translates the calls of OpenCode into its input.
 *
 * One default export serves both plugin APIs: OpenCode 1 calls `server`, OpenCode 2 calls `setup`.
 * A guard that cannot run, or a call that cannot be translated, warns and lets the call pass.
 */
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import path from "node:path";

const GUARD = "<SUITE>/ai-template/.claude/hooks/qs-guard.sh";
const REFUSED = 2;
const PATCH_FILE = /^\*\*\* (Add File|Update File|Delete File|Move to): (.+?)\s*$/;
// why: the guard reads "not valid JSON" as a weakening, so a protected file is refused and any
// other file passes; used when the resulting content cannot be told
const UNKNOWN_CONTENT = "(content unknown)";
const UNKNOWN_HINT =
  "\nA patch or an inexact edit of a protected file cannot be judged: use write with the whole new content.";

let bash = "";

/**
 * Return the bash that runs the guard. On Windows it is the one of Git, since the first `bash` of
 * the PATH can be the WSL one.
 *
 * @returns {string} the program to run.
 */
function findBash() {
  if (bash || process.platform !== "win32") {
    return bash || "bash";
  }
  const found = spawnSync("git", ["--exec-path"], { encoding: "utf8" });
  const candidate = path.resolve(String(found.stdout || "").trim(), "../../../bin/bash.exe");
  bash = found.status === 0 && existsSync(candidate) ? candidate : "bash";
  return bash;
}

/**
 * Name the guard's shell tool for the shell that OpenCode runs.
 *
 * @param {string} shell the configured shell, or "" when unknown.
 * @returns {string} "Bash" or "PowerShell".
 */
function shellTool(shell) {
  const name = path.basename(shell.replaceAll("\\", "/")).toLowerCase();
  if (/^(bash|sh|zsh|dash)(\.exe)?$/.test(name)) {
    return "Bash";
  }
  if (/^(pwsh|powershell)(\.exe)?$/.test(name) || process.platform === "win32") {
    return "PowerShell";
  }
  return "Bash";
}

/**
 * Return the text of a file with LF line ends, "" when it cannot be read.
 *
 * @param {string} file absolute path.
 * @returns {string} the content.
 */
function readText(file) {
  try {
    return readFileSync(file, "utf8").replaceAll("\r\n", "\n");
  } catch {
    return "";
  }
}

/**
 * Build the guard input of a whole-file write.
 *
 * @param {string} file path of the file.
 * @param {string} content the new content.
 * @returns {object} the tool name and input.
 */
function writeCall(file, content) {
  return { tool_name: "Write", tool_input: { file_path: file, content } };
}

/**
 * Build the guard input of an edit. OpenCode 1 also applies an edit whose old text only matches
 * loosely; the guard cannot tell its result, so it is judged as unknown content.
 *
 * @param {object} args the arguments of the edit tool.
 * @param {string} cwd the project folder.
 * @returns {object} the tool name and input.
 */
function editCall(args, cwd) {
  const file = String(args.filePath ?? args.path ?? "");
  const oldString = String(args.oldString ?? "").replaceAll("\r\n", "\n");
  if (oldString && !readText(path.resolve(cwd, file)).includes(oldString)) {
    return writeCall(file, UNKNOWN_CONTENT);
  }
  return {
    tool_name: "Edit",
    tool_input: {
      file_path: file,
      old_string: oldString,
      new_string: String(args.newString ?? ""),
      replace_all: Boolean(args.replaceAll),
    },
  };
}

/**
 * Build the guard inputs of a patch: an added file is a write of its lines, a removed or moved
 * one is an `rm`, a changed one has unknown content.
 *
 * @param {string} text the patch.
 * @returns {object[]} one tool name and input per operation.
 */
function patchCalls(text) {
  const calls = [];
  let added = null;
  let source = "";
  const remove = (file) => ({
    tool_name: "Bash",
    tool_input: { command: `rm -- '${file.replaceAll("'", String.raw`'\''`)}'` },
  });
  for (const line of text.split(/\r?\n/)) {
    const header = PATCH_FILE.exec(line);
    if (!header) {
      if (added && line.startsWith("+")) {
        added.tool_input.content += `${line.slice(1)}\n`;
      }
      continue;
    }
    const [, operation, file] = header;
    added = operation === "Add File" ? writeCall(file, "") : null;
    if (added) {
      calls.push(added);
    } else if (operation === "Delete File") {
      calls.push(remove(file));
    } else {
      if (operation === "Move to") {
        calls.push(remove(source));
      }
      calls.push(writeCall(file, UNKNOWN_CONTENT));
    }
    source = file;
  }
  return calls;
}

/**
 * Translate one OpenCode tool call into the calls that the guard understands.
 *
 * @param {string} tool the OpenCode tool.
 * @param {object} args its arguments.
 * @param {{directory: string, shell: string}} where the project folder and the configured shell.
 * @returns {object[]} the guard inputs without `cwd`, empty for a tool the guard does not judge.
 */
function translate(tool, args, where) {
  switch (tool) {
    case "bash":
    case "shell":
      return [
        { tool_name: shellTool(where.shell), tool_input: { command: String(args.command ?? "") } },
      ];
    case "write":
      return [writeCall(String(args.filePath ?? args.path ?? ""), String(args.content ?? ""))];
    case "edit":
      return [editCall(args, where.directory)];
    case "patch":
    case "apply_patch":
      return patchCalls(String(args.patchText ?? ""));
    default:
      return [];
  }
}

/**
 * Run the guard on one call.
 *
 * @param {object} payload the hook input.
 * @param {string} directory the project folder.
 * @param {(message: string) => void} warn reports a guard that did not judge the call.
 * @returns {string} the reason to refuse the call, "" to let it pass.
 */
function judge(payload, directory, warn) {
  const run = spawnSync(findBash(), [GUARD], {
    input: JSON.stringify(payload),
    encoding: "utf8",
    cwd: directory,
    env: { ...process.env, CLAUDE_PROJECT_DIR: directory },
    timeout: 30_000,
  });
  if (run.status === REFUSED) {
    return run.stderr.trim() || "qs-guard: refused";
  }
  if (run.status !== 0 || run.stdout.includes("systemMessage")) {
    const detail = run.error?.message || run.stdout || run.stderr || `exit ${run.status}`;
    warn(`qs-guard did not judge this call and let it pass: ${detail.trim()}`);
  }
  return "";
}

/**
 * Stop a tool call that the guard refuses.
 *
 * @param {string} tool the OpenCode tool.
 * @param {object} args its arguments.
 * @param {{directory: string, shell: string}} where the project folder and the configured shell.
 * @param {(message: string) => void} warn reports a guard that did not judge the call.
 * @throws {Error} with the reason of the guard when the call is refused.
 */
function guard(tool, args, where, warn) {
  let reason = "";
  try {
    const cwd = args?.workdir ? path.resolve(where.directory, args.workdir) : where.directory;
    for (const call of translate(tool, args ?? {}, where)) {
      reason = judge({ ...call, cwd }, where.directory, warn);
      if (reason) {
        reason += call.tool_input.content === UNKNOWN_CONTENT ? UNKNOWN_HINT : "";
        break;
      }
    }
  } catch (error) {
    warn(`qs-guard failed and let the call pass: ${error?.message ?? error}`);
  }
  if (reason) {
    throw new Error(reason);
  }
}

export default {
  id: "qs-guard",

  /**
   * Register the guard (OpenCode 2 plugin API).
   *
   * @param {object} ctx the plugin context.
   * @returns {Promise<void>} resolved once the hook is registered.
   */
  async setup(ctx) {
    const where = { directory: ctx.location.directory, shell: process.env.SHELL || "" };
    await ctx.tool.hook("execute.before", (event) => {
      guard(event.tool, event.input, where, (message) => console.warn(message));
    });
  },

  /**
   * Return the hooks of the guard (OpenCode 1 plugin API).
   *
   * @param {{directory: string, client?: object}} input the plugin input.
   * @returns {Promise<object>} the `config` and `tool.execute.before` hooks.
   */
  async server({ directory, client }) {
    const where = { directory, shell: process.env.SHELL || "" };
    const warn = (message) => {
      console.warn(message);
      client?.app?.log({ body: { service: "qs-guard", level: "warn", message } })?.catch(() => {});
    };
    return {
      config: async (config) => {
        where.shell = config?.shell || where.shell;
      },
      "tool.execute.before": async (input, output) => {
        guard(input.tool, output.args, where, warn);
      },
    };
  },
};
