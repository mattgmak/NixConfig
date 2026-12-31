// Provision uniwind-pro through the Individual license.
// The keyring cannot unlock on this host. Run from a worktree root:
//   . ~/.config/uniwind/env && node <this script> [worktree-root]
const root = process.argv[2] ?? process.cwd();
const mod = await import(`${root}/node_modules/uniwind/pre/postinstall/install.js`);
const token = process.env.UNIWIND_AUTH_TOKEN;
if (!token) throw new Error("UNIWIND_AUTH_TOKEN missing. Read reference/uniwind-auth.md.");
const handle = process.argv[3] ?? "DrPOM";
await mod.downloadFromCLI({ account: handle, password: token });
console.log("done");
