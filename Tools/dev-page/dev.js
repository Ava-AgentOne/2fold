// 2fold's test page: draws Markdown with the same files the app uses, in any browser.
// Start it from the hub with the "twofold-dev" entry in .claude/launch.json, then open
// http://localhost:8790/dev.html. To try other files, put them (or links to them) in
// samples/; only the Feature Tour link there is kept in git.
const pick = document.getElementById('pick');
async function list() {
  const html = await (await fetch('../samples/')).text();
  return [...html.matchAll(/href="([^"]+\.md)"/g)].map(m => decodeURIComponent(m[1]));
}
async function show(name) {
  const text = await (await fetch('../samples/' + encodeURIComponent(name))).text();
  Twofold.load(text, new URL('../samples/', location.href).href, 0);
  location.hash = name;
}
list().then(names => {
  for (const n of names) pick.add(new Option(n, n));
  pick.value = decodeURIComponent(location.hash.slice(1)) || names[0];
  show(pick.value);
});
pick.onchange = () => show(pick.value);
