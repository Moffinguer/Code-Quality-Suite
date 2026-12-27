/**
 * OpenCode plugin: after a tool edits, writes or patches files, run the quality gate on each of
 * them with the command that Claude Code runs as its PostToolUse hook (`qs-run.sh --hook`) and add
 * the findings to the result of the tool, where the agent reads them.
 *
 * One default export serves both plugin APIs: OpenCode 1 calls `server`, OpenCode 2 calls `setup`.
 * A gate that cannot run adds a warning instead and never fails the call.
 */
import { execFile, spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import path from "node:path";

const GATE = "<SUITE>/scripts/qs-run.sh";
const FINDINGS = 2;
const TIMEOUT_MS = 300_000;
const PATCHED_FILE = /^\*\*\* (?:Add File|Update File|Move to): (.+?)\s*$/gm;

let bash = "";
// why: the runs of one repository share a file list, so parallel tool calls must take turns
let queue = Promise.resolve();

/**
 * Return the bash that runs the gate. On Windows it is the one of Git, since the first `bash` of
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
 * Name the files that a tool call leaves on disk.
 *
 * @param {string} tool the OpenCode tool.
 * @param {object} args its arguments.
 * @returns {string[]} the paths as the call gave them, empty for a tool that changes no file.
 */
function changedFiles(tool, args) {
  switch (tool) {
    case "write":
    case "edit":
      return [String(args.filePath ?? args.path ?? "")].filter(Boolean);
    case "patch":
    case "apply_patch":
      return [
        ...new Set(Array.from(String(args.patchText ?? "").matchAll(PATCHED_FILE), (m) => m[1])),
      ];
    default:
      return [];
  }
}

/**
 * Run the gate on one file, with the input that Claude Code gives its hook.
 *
 * @param {string} file absolute path of the file.
 * @param {string} directory the project folder.
 * @returns {Promise<{findings: string, failure: string}>} the findings of the gate, or why it
 *   could not run; both "" for a clean file.
 */
function runGate(file, directory) {
  return new Promise((resolve) => {
    const options = {
      cwd: directory,
      encoding: "utf8",
      env: { ...process.env, CLAUDE_PROJECT_DIR: directory },
      timeout: TIMEOUT_MS,
    };
    const child = execFile(findBash(), [GATE, "--hook"], options, (error, stdout, stderr) => {
      if (!error) {
        resolve({ findings: "", failure: "" });
      } else if (error.code === FINDINGS) {
        resolve({ findings: stderr.trim(), failure: "" });
      } else {
        resolve({ findings: "", failure: (stderr || stdout || error.message).trim() });
      }
    });
    // why: a gate that dies before reading its input would otherwise crash the program
    child.stdin.on("error", () => {});
    child.stdin.end(JSON.stringify({ tool_input: { file_path: file } }));
  });
}

/**
 * Run the gate on every file that a tool call changed, one at a time.
 *
 * @param {string} tool the OpenCode tool.
 * @param {object} args its arguments.
 * @param {string} directory the project folder.
 * @param {(message: string) => void} warn reports a gate that did not check a file.
 * @returns {Promise<string>} the text for the agent, "" when there is nothing to say.
 */
async function check(tool, args, directory, warn) {
  const texts = [];
  try {
    for (const name of changedFiles(tool, args ?? {})) {
      const turn = queue.then(() => runGate(path.resolve(directory, name), directory));
      queue = turn.catch(() => {});
      const { findings, failure } = await turn;
      if (failure) {
        const message = `qs-gate did not check ${name}: ${failure}`;
        warn(message);
        texts.push(message);
      } else if (findings) {
        texts.push(findings);
      }
    }
  } catch (error) {
    const message = `qs-gate failed and checked nothing: ${error?.message ?? error}`;
    warn(message);
    texts.push(message);
  }
  return texts.join("\n\n");
}

export default {
  id: "qs-gate",

  /**
   * Register the gate (OpenCode 2 plugin API).
   *
   * @param {object} ctx the plugin context.
   * @returns {Promise<void>} resolved once the hook is registered.
   */
  async setup(ctx) {
    const { directory } = ctx.location;
    await ctx.tool.hook("execute.after", async (event) => {
      if (event.status !== "completed") {
        return;
      }
      const warn = (message) => console.warn(message);
      const text = await check(event.tool, event.input, directory, warn);
      if (text) {
        const { content = [] } = event.result;
        const items = typeof content === "string" ? [{ type: "text", text: content }] : content;
        event.result = { ...event.result, content: [...items, { type: "text", text }] };
      }
    });
  },

  /**
   * Return the hooks of the gate (OpenCode 1 plugin API).
   *
   * @param {{directory: string, client?: object}} input the plugin input.
   * @returns {Promise<object>} the `tool.execute.after` hook.
   */
  async server({ directory, client }) {
    const warn = (message) => {
      console.warn(message);
      client?.app?.log({ body: { service: "qs-gate", level: "warn", message } })?.catch(() => {});
    };
    return {
      "tool.execute.after": async (input, output) => {
        const text = await check(input.tool, input.args, directory, warn);
        if (text) {
          output.output = `${output.output ?? ""}\n\n${text}`;
        }
      },
    };
  },
};
