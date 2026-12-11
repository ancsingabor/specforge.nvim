// SpecForge launcher: toggles a per-space pane running `nvim -c SpecForge`.
// Opened as an invisible popup by `mod.open:specforge` (key or palette); does
// one toggle, then closes itself. See RECIPE.md.
import { View, div } from "gpui-kit";
import { checking, closeOverlay, exec, focused, hc, notify, props, run, spaces, terminals } from "herdr";

const LABEL = "specforge.launcher";
const SPECFORGE_CHECK = ["--headless", "-c", "if exists(':SpecForge') != 2 | cquit | endif", "-c", "q"];

// Cached across opens for this app session (module code runs once per source version).
const seen = { specforge: false };

function warn(body) {
  notify({ title: "SpecForge", body, level: "warning" });
}

async function runs(command, args) {
  try {
    return (await exec(command, args, { timeout: 15000 })).code === 0;
  } catch (_) {
    return false; // not installed, or could not start
  }
}

async function toggle() {
  const f = focused();
  if (!f || !f.space) return;
  const space = spaces().find((s) => s.id === f.space);
  if (space && space.machine) return warn("SpecForge supports spaces on this computer only");

  const launcher = terminals().find((t) => t.labels && t.labels[LABEL] === f.space);
  if (launcher) {
    // Shown while the app's herdr.space label is on it; parked otherwise.
    if (launcher.labels["herdr.space"]) run("terminal.park", { terminal: launcher.address });
    else run("terminal.keep", { terminal: launcher.address, place: "right" });
    return;
  }

  if (!(await runs("nvim", ["--version"]))) return warn("Neovim was not found; SpecForge needs 0.10 or newer");
  if (!seen.specforge) {
    if (!(await runs("nvim", SPECFORGE_CHECK))) return warn("SpecForge is not installed in Neovim; see RECIPE.md");
    seen.specforge = true;
  }
  const args = ["run", "--bg", "--json", "--no-parent"];
  if (f.cwd) args.push("--cwd", f.cwd);
  args.push("--label", "herdr.space=" + f.space, "--label", "herdr.tab=" + f.tab, "--label", LABEL + "=" + f.space);
  args.push("--", "nvim", "-c", "SpecForge");
  const r = await hc(args);
  if (r.code !== 0) warn("Could not start SpecForge: " + (r.stderr || r.stdout).trim().slice(0, 200));
}

export default class SpecForge extends View {
  init(_props, cx) {
    if (checking()) return;
    const overlay = props().overlay;
    cx.spawn(async () => {
      try {
        await toggle();
      } catch (e) {
        warn(String(e));
      }
      closeOverlay(overlay);
    });
  }

  render() {
    return div();
  }
}
