# Third-party notices for the private Python runtime

Jingyan bundles CPython 3.12.16 from Astral's
[python-build-standalone release 20261124](https://github.com/astral-sh/python-build-standalone/releases/tag/20261124).
The Apple Silicon and Intel distributions keep their original license files in each interpreter's
standard library and included packages. The `Notices` directory additionally reproduces the upstream
source release's license corpus at commit `48d61fcd7d85d7013b95576f62f779008c316a63`.
That corpus covers more components than are linked into the macOS builds. Exact upstream archive
URLs and SHA-256 digests are recorded in `Notices/python-runtime.json`.
