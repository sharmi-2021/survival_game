"""Prepares the browser build for hosts that do not serve .pck files.

Usage:  python3 tools/make_share_page.py build/web build/share

The game data is stored as base64 text and a few lines in index.html turn it
back into the original file. A normal web host does not need this step.
"""
import base64
import pathlib
import shutil
import sys

src, dst = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
dst.mkdir(parents=True, exist_ok=True)
for f in src.iterdir():
    if f.is_file() and f.suffix != ".pck":
        shutil.copy(f, dst / f.name)
(dst / "index.pck.txt").write_text(base64.b64encode((src / "index.pck").read_bytes()).decode())

META = ('<meta name="claude:search" content="A playable 3D survival game prototype set in a forest valley with a river, '
        'waterfall and mountains. Walk, run and jump in third person with keyboard and mouse, a gamepad or touch. '
        'Milestone 1 of a survival adventure, similar in feel to open-world exploration games.">')
PATCH = """<script>
// The game data travels as text; hand the engine the original bytes.
{
	const original = window.fetch.bind(window);
	window.fetch = async (what, options) => {
		if (!String(what.url || what).endsWith('index.pck')) return original(what, options);
		const reply = await original('index.pck.txt');
		if (!reply.ok) return reply;
		const text = atob(await reply.text());
		const bytes = new Uint8Array(text.length);
		for (let i = 0; i < text.length; i++) bytes[i] = text.charCodeAt(i);
		return new Response(bytes, { headers: { 'Content-Type': 'application/octet-stream' } });
	};
}
</script>"""
page = (dst / "index.html").read_text()
if "claude:search" not in page:
    page = page.replace("</title>", "</title>\n" + META, 1)
page = page.replace("</head>", PATCH + "\n</head>", 1)
(dst / "index.html").write_text(page)
print("written to", dst)
