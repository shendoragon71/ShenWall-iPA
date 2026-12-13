import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SELECTOR = ROOT / "scripts/select-stable-xcode.py"


class SelectStableXcodeTests(unittest.TestCase):
    def make_fake_xcode(self, applications, app_name, version):
        executable = applications / app_name / "Contents/Developer/usr/bin/xcodebuild"
        executable.parent.mkdir(parents=True)
        executable.write_text(
            "#!/bin/sh\nprintf 'Xcode " + version + "\\nBuildVersion test\\n'\n",
            encoding="utf-8",
        )
        executable.chmod(0o755)

    def run_selector(self, applications, *arguments):
        environment = os.environ.copy()
        environment["XCODE_APPS_PATH"] = str(applications)
        environment.pop("DEVELOPER_DIR", None)
        return subprocess.run(
            [sys.executable, str(SELECTOR), *arguments],
            env=environment,
            capture_output=True,
            text=True,
        )

    def test_discovers_codemagic_style_xcode_app_and_skips_major_27_by_default(self):
        with tempfile.TemporaryDirectory() as temporary:
            applications = Path(temporary)
            self.make_fake_xcode(applications, "Xcode.app", "26.4")
            self.make_fake_xcode(applications, "Xcode-27.app", "27.2")

            result = self.run_selector(applications)

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), str(applications / "Xcode.app"))
            self.assertIn("Xcode 26.4", result.stderr)

    def test_rejects_27_2_without_explicit_confirmation(self):
        with tempfile.TemporaryDirectory() as temporary:
            applications = Path(temporary)
            self.make_fake_xcode(applications, "Xcode.app", "27.2")

            result = self.run_selector(applications)

            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Detected Xcode versions: 27.2", result.stderr)

    def test_accepts_confirmed_27_2_for_codemagic(self):
        with tempfile.TemporaryDirectory() as temporary:
            applications = Path(temporary)
            self.make_fake_xcode(applications, "Xcode.app", "27.2")

            result = self.run_selector(applications, "--allow-xcode-27.2")

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), str(applications / "Xcode.app"))
            self.assertIn("Xcode 27.2", result.stderr)

    def test_accepts_confirmed_27_3_rc_for_codemagic(self):
        with tempfile.TemporaryDirectory() as temporary:
            applications = Path(temporary)
            self.make_fake_xcode(applications, "Xcode.app", "27.3")

            result = self.run_selector(applications, "--allow-xcode-27.3-rc")

            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), str(applications / "Xcode.app"))
            self.assertIn("Xcode 27.3", result.stderr)

    def test_does_not_accept_versions_after_27_3(self):
        with tempfile.TemporaryDirectory() as temporary:
            applications = Path(temporary)
            self.make_fake_xcode(applications, "Xcode.app", "27.4")

            result = self.run_selector(applications, "--allow-xcode-27.3-rc")

            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Detected Xcode versions: 27.4", result.stderr)


if __name__ == "__main__":
    unittest.main()
