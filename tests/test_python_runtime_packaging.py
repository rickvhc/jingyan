import importlib.util
import io
import tarfile
import tempfile
import unittest
from pathlib import Path


helper = Path(__file__).resolve().parents[1] / "installer/macos/scripts/prepare-python.py"


class PythonRuntimePackagingTests(unittest.TestCase):
    def runtime_helper(self):
        self.assertTrue(helper.is_file(), "Missing pinned interpreter preparation helper")
        spec = importlib.util.spec_from_file_location("prepare_python", helper)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_validation_rejects_escape_links_and_descendants_of_links(self):
        module = self.runtime_helper()
        for target, descendant in (("../../outside", None), ("/tmp", None), ("real", "link"),
                                   ("real", "LINK")):
            with self.subTest(target=target, descendant=descendant):
                data = io.BytesIO()
                with tarfile.open(fileobj=data, mode="w") as archive:
                    symlink = tarfile.TarInfo("python/link")
                    symlink.type = tarfile.SYMTYPE
                    symlink.linkname = target
                    archive.addfile(symlink)
                    if descendant:
                        archive.addfile(tarfile.TarInfo(f"python/{descendant}/file"))
                data.seek(0)
                with tarfile.open(fileobj=data, mode="r") as archive:
                    with self.assertRaises(ValueError):
                        module.validate_members(archive.getmembers())

    def test_corrupt_cached_archive_is_rejected_before_use(self):
        module = self.runtime_helper()
        with tempfile.TemporaryDirectory() as temporary:
            cache = Path(temporary)
            (cache / "python.tar.gz").write_bytes(b"bad")
            entry = {"filename": "python.tar.gz", "size": 3, "sha256": "0" * 64}
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                module.cached_archive(entry, cache, offline=True)
