#!/usr/bin/env python3
"""Prepares fake codesigning profiles matching Safegram's bundle_id (org.safegram.tilav)
for unsigned / Sideloadly IPA builds on CI, and optionally bootstraps configuration-repository
for standalone host unit tests."""

import argparse
import os
import platform
import plistlib
import shutil
import subprocess
import tempfile


SIGNING_IDENTITY = "Apple Distribution: Telegram FZ-LLC (C67CF9S4VU)"
KEYCHAIN_NAME = "temp.keychain"
OLD_BUNDLE_ID = "ph.telegra.Telegraph"


def rewrite_value(val, new_bundle_id):
    if isinstance(val, str):
        return val.replace(OLD_BUNDLE_ID, new_bundle_id)
    if isinstance(val, list):
        return [rewrite_value(item, new_bundle_id) for item in val]
    if isinstance(val, dict):
        return {k: rewrite_value(v, new_bundle_id) for k, v in val.items()}
    return val


def patch_module_bazel_for_intel_host(base_path):
    if platform.machine() != "x86_64":
        return
    mod_path = os.path.join(base_path, "MODULE.bazel")
    with open(mod_path, "r", encoding="utf-8") as f:
        text = f.read()
    updated = (
        text.replace("wasi-sdk-33.0-arm64-macos", "wasi-sdk-33.0-x86_64-macos")
        .replace(
            "85c997a2665ead91673b5bb88b7d0df3fc8900df3bfa244f720d478187bbdc78",
            "18f3f201ba9734e6a4455b0b6410690395a55e9ffa9f6f5066f66083a94b93b3",
        )
        .replace("lean-4.34.1-darwin_aarch64", "lean-4.34.1-darwin")
        .replace(
            "65f22a4f047738ec742667b3247e836a86ebf06eabc12655c3dee00637e37866",
            "c2fee70250444e46c1106a27bddfef948d1e563eef431eaac05bb946b2f73d3a",
        )
    )
    if updated != text:
        with open(mod_path, "w", encoding="utf-8") as f:
            f.write(updated)
        print("Patched MODULE.bazel host archives for x86_64 macOS runner.")


def bootstrap_empty_config_repo(base_path, bazel_path):
    patch_module_bazel_for_intel_host(base_path)
    cfg_repo = os.path.join(base_path, "build-input", "configuration-repository")
    prov_dir = os.path.join(cfg_repo, "provisioning")
    os.makedirs(prov_dir, exist_ok=True)

    with open(os.path.join(cfg_repo, "WORKSPACE"), "w", encoding="utf-8") as f:
        f.write("")
    with open(os.path.join(cfg_repo, "MODULE.bazel"), "w", encoding="utf-8") as f:
        f.write('module(\n    name = "build_configuration",\n)\n')
    with open(os.path.join(cfg_repo, "BUILD"), "w", encoding="utf-8") as f:
        f.write("")
    with open(os.path.join(prov_dir, "BUILD"), "w", encoding="utf-8") as f:
        f.write("exports_files([])\n")
    with open(os.path.join(cfg_repo, "variables.bzl"), "w", encoding="utf-8") as f:
        f.write(
            f'telegram_bazel_path = "{bazel_path}"\n'
            'telegram_use_xcode_managed_codesigning = True\n'
            'telegram_bundle_id = "org.safegram.tilav"\n'
            'telegram_api_id = "36565785"\n'
            'telegram_api_hash = "bc40111262f40ddd9ba0358b5fad200a"\n'
            'telegram_team_id = "C67CF9S4VU"\n'
            'telegram_is_internal_build = "false"\n'
            'telegram_is_appstore_build = "true"\n'
            'telegram_appstore_id = "0"\n'
            'telegram_app_specific_url_scheme = "safegram"\n'
            'telegram_premium_iap_product_id = ""\n'
            'telegram_aps_environment = "production"\n'
            'telegram_enable_siri = False\n'
            'telegram_enable_icloud = False\n'
            'telegram_enable_watch = False\n'
            'telegram_has_widget_runtime_extension = False\n'
        )


def generate_fake_codesigning(base_path, bundle_id, output_dir):
    src_certs = os.path.join(base_path, "build-system", "fake-codesigning", "certs")
    src_profiles = os.path.join(base_path, "build-system", "fake-codesigning", "profiles")

    dst_certs = os.path.join(output_dir, "certs")
    dst_profiles = os.path.join(output_dir, "profiles")
    if os.path.exists(output_dir):
        shutil.rmtree(output_dir)
    os.makedirs(dst_certs, exist_ok=True)
    os.makedirs(dst_profiles, exist_ok=True)

    for name in os.listdir(src_certs):
        s = os.path.join(src_certs, name)
        if os.path.isfile(s):
            shutil.copyfile(s, os.path.join(dst_certs, name))

    for name in sorted(os.listdir(src_profiles)):
        if not name.endswith(".mobileprovision"):
            continue
        raw = open(os.path.join(src_profiles, name), "rb").read()
        start = raw.find(b"<?xml")
        end = raw.find(b"</plist>")
        if start < 0 or end < 0:
            raise RuntimeError(f"Could not locate XML plist inside {name}")
        plist_bytes = raw[start : end + len(b"</plist>")]
        data = plistlib.loads(plist_bytes)
        data.pop("DER-Encoded-Profile", None)
        rewritten = rewrite_value(data, bundle_id)

        fd, tmp_plist = tempfile.mkstemp(suffix=".plist")
        os.close(fd)
        try:
            with open(tmp_plist, "wb") as f:
                plistlib.dump(rewritten, f)
            dst_file = os.path.join(dst_profiles, name)
            subprocess.check_call([
                "/usr/bin/security",
                "cms",
                "-S",
                "-k",
                KEYCHAIN_NAME,
                "-N",
                SIGNING_IDENTITY,
                "-i",
                tmp_plist,
                "-o",
                dst_file,
            ])
        finally:
            if os.path.exists(tmp_plist):
                os.unlink(tmp_plist)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--bootstrap-config-only", action="store_true")
    parser.add_argument("--bazel", default="./build-input/bazel-9.2.0-darwin-arm64")
    parser.add_argument("--bundle-id", default="org.safegram.tilav")
    parser.add_argument("--output-dir", default="build-input/fake-codesigning-safegram")
    args = parser.parse_args()

    base_path = os.getcwd()
    if args.bootstrap_config_only:
        bootstrap_empty_config_repo(base_path, os.path.abspath(args.bazel))
        return

    generate_fake_codesigning(base_path, args.bundle_id, os.path.abspath(args.output_dir))


if __name__ == "__main__":
    main()
