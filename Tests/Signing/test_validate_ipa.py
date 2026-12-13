import importlib.util
import plistlib
from pathlib import Path
import tempfile
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("validate_ipa", ROOT / "scripts/validate_ipa.py")
validator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(validator)


class UnsignedIPATests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.ipa = Path(self.temp.name) / "sample.ipa"
        self.info = {
            "CFBundleIdentifier": "com.example.shenwall",
            "CFBundleExecutable": "ShenWall",
            "CFBundlePackageType": "APPL",
            "MinimumOSVersion": "16.0",
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
        }

    def make_ipa(self, info=None, extras=None, include_executable=True):
        with ZipFile(self.ipa, "w") as archive:
            archive.writestr("Payload/ShenWall.app/Info.plist", plistlib.dumps(info if info is not None else self.info))
            if include_executable:
                archive.writestr("Payload/ShenWall.app/ShenWall", b"fixture")
            for name, content in (extras or {}).items():
                archive.writestr(name, content)

    def test_valid_ipa_and_bundle_override(self):
        self.make_ipa()
        result = validator.validate_ipa(self.ipa, "com.example.shenwall")
        self.assertEqual(result["bundle_id"], "com.example.shenwall")
        self.assertEqual(result["minimum_ios"], "16.0")

    def test_invalid_bundle_ids(self):
        for value in ["", "test", "com..bad", "com.bad space.app", "$(PRODUCT_BUNDLE_IDENTIFIER)", "com.bad/app", "com.тест.app"]:
            with self.subTest(value=value), self.assertRaises(ValueError):
                validator.validate_bundle_id(value)
        validator.validate_bundle_id("org.example-company.ShenWall")

    def test_signing_artifacts_are_rejected(self):
        for path in ["Payload/ShenWall.app/embedded.mobileprovision", "Payload/ShenWall.app/_CodeSignature/CodeResources", "Payload/ShenWall.app/archived-expanded-entitlements.xcent"]:
            with self.subTest(path=path):
                self.make_ipa(extras={path: b"placeholder"})
                with self.assertRaisesRegex(ValueError, "signing artifact"):
                    validator.validate_ipa(self.ipa)

    def test_expected_identifier_must_match(self):
        self.make_ipa()
        with self.assertRaisesRegex(ValueError, "does not match"):
            validator.validate_ipa(self.ipa, "com.example.other")

    def test_missing_executable(self):
        self.make_ipa(include_executable=False)
        with self.assertRaisesRegex(ValueError, "executable is missing"):
            validator.validate_ipa(self.ipa)

    def test_rejects_simulator_build(self):
        self.info["CFBundleSupportedPlatforms"] = ["iPhoneSimulator"]
        self.make_ipa()
        with self.assertRaisesRegex(ValueError, "iPhoneOS"):
            validator.validate_ipa(self.ipa)

    def test_rejects_multiple_top_level_apps(self):
        self.make_ipa(extras={"Payload/Other.app/Info.plist": plistlib.dumps(self.info)})
        with self.assertRaisesRegex(ValueError, "exactly one"):
            validator.validate_ipa(self.ipa)

    def test_rejects_non_dictionary_plist(self):
        self.make_ipa(info=["not", "a", "dictionary"])
        with self.assertRaisesRegex(ValueError, "must be a dictionary"):
            validator.validate_ipa(self.ipa)

    def test_rejects_bad_package_type_and_identifier(self):
        self.info["CFBundlePackageType"] = "BNDL"
        self.make_ipa()
        with self.assertRaisesRegex(ValueError, "not APPL"):
            validator.validate_ipa(self.ipa)
        self.info["CFBundleIdentifier"] = "$(PRODUCT_BUNDLE_IDENTIFIER)"
        self.make_ipa()
        with self.assertRaisesRegex(ValueError, "Bundle ID"):
            validator.validate_ipa(self.ipa)


if __name__ == "__main__":
    unittest.main()
