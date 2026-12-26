// qs-md-keep-text.mjs - preload (node --import) of the markdownlint fixer: MD037 reports, never edits.
// why: MD037 fires on markers that are literal text ("FEAT_ y BUG_", "2 * 3 * 4"), so removing the
// spaces changes what the reader sees. Switching the rule off in the generated config is not enough:
// a project's own .markdownlint.* file replaces that config.
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const npm = process.env.QS_NPM || "/opt/npm";
// why no try: if the rule cannot be guarded, the fixer must fail instead of rewriting text
const { default: md037 } = await import(
  pathToFileURL(join(npm, "node_modules", "markdownlint", "lib", "md037.mjs")).href
);
const check = md037.function;

/**
 * Run MD037 and strip the automatic fix from every finding.
 *
 * @param {object} params - markdownlint rule parameters.
 * @param {(error: object) => void} onError - markdownlint finding reporter.
 * @returns {void}
 * @throws whatever the original rule throws.
 */
md037.function = function keepText(params, onError) {
  check(params, (error) => onError({ ...error, fixInfo: undefined }));
};
