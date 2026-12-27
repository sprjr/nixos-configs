#!/usr/bin/env python3
"""Create, check and build Android home screen widgets without Gradle. Stdlib only."""

import argparse
import hashlib
import json
import os
import platform
import re
import secrets
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path
from urllib.parse import parse_qsl, urlsplit
from xml.sax.saxutils import escape

API = 36
MIN_API = 31
BUILD_TOOLS = "36.0.0"
SDK_REPO = "https://dl.google.com/android/repository/"
JDK_API = (
    "https://api.adoptium.net/v3/assets/latest/21/hotspot"
    "?architecture=x64&image_type=jdk&os=linux&vendor=eclipse"
)

HERMES_HOME = Path(os.environ.get("HERMES_HOME") or Path.home() / ".hermes")
WORK = Path(os.environ.get("ANDROID_WIDGET_HOME", "/opt/data/android-widget"))
SDK = Path(os.environ.get("ANDROID_WIDGET_SDK", "/opt/data/.cache/android-widget-sdk"))
TEMPLATE = Path(__file__).resolve().parent.parent / "templates" / "app"

# Classes a launcher can inflate from another app's layout.
REMOTE_VIEWS = {
    "FrameLayout", "GridLayout", "LinearLayout", "RelativeLayout",
    "AdapterViewFlipper", "AnalogClock", "Button", "CheckBox", "Chronometer",
    "GridView", "ImageButton", "ImageView", "ListView", "ProgressBar",
    "RadioButton", "RadioGroup", "StackView", "Switch", "TextClock", "TextView",
    "ViewFlipper", "ViewStub", "include", "merge",
}
TONES = {"", "ok", "warn", "bad", "muted"}
SECRET = re.compile(r"token|secret|passw|api_?key|auth|signature", re.I)


def die(message, code=1):
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(code)


def run(*args):
    env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "JAVA_HOME": str(java_home()), "LANG": "C.UTF-8"}
    result = subprocess.run([str(a) for a in args], capture_output=True, text=True, env=env)
    if result.returncode:
        die(f"{Path(str(args[0])).name} failed\n{(result.stdout + result.stderr).strip()[-6000:]}")
    return result.stdout


# Toolchain

def download(url, dest, algorithm, digest):
    print(f"downloading {url}")
    hasher = hashlib.new(algorithm)
    with urllib.request.urlopen(url, timeout=60) as response, open(dest, "wb") as out:
        while chunk := response.read(1 << 20):
            hasher.update(chunk)
            out.write(chunk)
    if hasher.hexdigest() != digest.lower():
        die(f"checksum mismatch for {url}")


def install(archive, dest):
    """Unpack an archive that holds one top-level folder, and move that folder to dest."""
    staging = Path(tempfile.mkdtemp(dir=dest.parent))
    try:
        if zipfile.is_zipfile(archive):
            with zipfile.ZipFile(archive) as z:
                z.extractall(staging)
                for info in z.infolist():
                    mode = info.external_attr >> 16 & 0o777
                    if mode and not info.is_dir():
                        (staging / info.filename).chmod(mode | 0o600)
        else:
            with tarfile.open(archive) as t:
                t.extractall(staging, filter="data")
        tops = list(staging.iterdir())
        if len(tops) != 1:
            die(f"unexpected layout in {archive.name}")
        tops[0].rename(dest)
    finally:
        shutil.rmtree(staging, ignore_errors=True)


def find_sdk_package(xml, path):
    """Return (url, sha1) of the Linux archive for an exact SDK package path."""
    for package in ET.fromstring(xml).iter("remotePackage"):
        if package.get("path") != path:
            continue
        for archive in package.iter("archive"):
            if archive.findtext("host-os", "linux") == "linux":
                complete = archive.find("complete")
                return SDK_REPO + complete.findtext("url").strip(), complete.findtext("checksum").strip()
    die(f"{path} is not in the Android SDK repository; update API and BUILD_TOOLS in this script")


def java_home():
    if (SDK / "jdk/bin/javac").exists():
        return SDK / "jdk"
    javac = shutil.which("javac")
    if javac and shutil.which("keytool"):
        return Path(javac).resolve().parent.parent
    return SDK / "jdk"


def toolchain():
    tools = {
        "javac": java_home() / "bin/javac",
        "java": java_home() / "bin/java",
        "keytool": java_home() / "bin/keytool",
        "android_jar": SDK / "platform/android.jar",
        "aapt2": SDK / "build-tools/aapt2",
        "zipalign": SDK / "build-tools/zipalign",
        "d8": SDK / "build-tools/lib/d8.jar",
        "apksigner": SDK / "build-tools/lib/apksigner.jar",
    }
    return tools, [name for name, path in tools.items() if not path.exists()]


def cmd_setup(args):
    _, missing = toolchain()
    if not missing:
        print(f"toolchain ready in {SDK}")
        return
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        die("the Android build tools for Linux are x86_64 only")
    if not args.accept_licenses:
        die("the user must accept the Android SDK licence first: "
            "https://developer.android.com/studio/terms\n"
            "After an explicit yes, run setup again with --accept-licenses", 3)
    SDK.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=SDK) as tmp:
        archive = Path(tmp) / "archive"
        if not java_home().joinpath("bin/javac").exists():
            with urllib.request.urlopen(JDK_API, timeout=60) as response:
                package = json.load(response)[0]["binary"]["package"]
            download(package["link"], archive, "sha256", package["checksum"])
            install(archive, SDK / "jdk")
        with urllib.request.urlopen(SDK_REPO + "repository2-3.xml", timeout=60) as response:
            index = response.read()
        for path, name in ((f"build-tools;{BUILD_TOOLS}", "build-tools"),
                           (f"platforms;android-{API}", "platform")):
            if not (SDK / name).exists():
                url, sha1 = find_sdk_package(index, path)
                download(url, archive, "sha1", sha1)
                install(archive, SDK / name)
    _, missing = toolchain()
    if missing:
        die(f"still missing after setup: {', '.join(missing)}")
    print(f"toolchain ready in {SDK}")


# Project

def project_dir(widget_id):
    if not re.fullmatch(r"[a-z][a-z0-9_]{1,30}", widget_id):
        die("id must be 2-31 characters: a-z, 0-9 and _, starting with a letter")
    return WORK / "projects" / widget_id


def load(widget_id):
    path = project_dir(widget_id) / "widget.json"
    if not path.exists():
        die(f"no such widget: {path}")
    try:
        return json.loads(path.read_text())
    except ValueError as e:
        die(f"{path}: {e}")


def cmd_new(args):
    project = project_dir(args.id)
    if project.exists():
        die(f"{project} already exists; edit it instead")
    shutil.copytree(TEMPLATE, project / "app")
    # The skill may be deployed read-only.
    for path in [project, *project.rglob("*")]:
        path.chmod(0o755 if path.is_dir() else 0o644)
    config = {
        "id": args.id,
        "label": args.label,
        "description": args.description or args.label,
        "url": args.url,
        "tap": args.tap,
        "refresh_minutes": args.refresh,
        "cells": args.cells,
        "ca": args.ca,
    }
    (project / "widget.json").write_text(json.dumps(config, indent=2, ensure_ascii=False) + "\n")
    print(project)


def config_problems(c):
    problems = []
    for key in ("id", "label", "description", "url"):
        if not isinstance(c.get(key), str) or not c[key].strip():
            problems.append(f"widget.json: {key} must be a non-empty string")
    if problems:
        return problems
    if len(c["label"]) > 30:
        problems.append("widget.json: label is longer than 30 characters")
    url = urlsplit(c["url"])
    if url.scheme not in ("http", "https") or not url.hostname:
        problems.append("widget.json: url must be an absolute http(s) address")
    for key in ("url", "tap"):
        parts = urlsplit(c.get(key) or "")
        if parts.username or parts.password or any(SECRET.search(k) for k, _ in parse_qsl(parts.query)):
            problems.append(f"widget.json: {key} holds a credential, and anyone with the APK can read it")
    minutes = c.get("refresh_minutes")
    if type(minutes) is not int or not 15 <= minutes <= 1440:
        problems.append("widget.json: refresh_minutes must be 15-1440 (Android's minimum period is 15)")
    cells = c.get("cells")
    if not (isinstance(cells, list) and len(cells) == 2
            and all(type(n) is int and 1 <= n <= 6 for n in cells) and cells[0] >= 2):
        problems.append("widget.json: cells must be [width 2-6, height 1-6]")
    if c.get("ca"):
        ca = Path(c["ca"])
        if not ca.is_file():
            problems.append(f"widget.json: ca file not found: {ca}")
        else:
            pem = ca.read_text(errors="replace")
            if "BEGIN CERTIFICATE" not in pem or "PRIVATE KEY" in pem:
                problems.append("widget.json: ca must be a PEM certificate with no private key")
    return problems


def source_problems(app):
    problems = []
    for path in sorted(app.rglob("*.xml")):
        try:
            root = ET.parse(path).getroot()
        except ET.ParseError as e:
            problems.append(f"{path.relative_to(app)}: {e}")
            continue
        if path.parent.name.startswith("layout"):
            for tag in sorted({node.tag for node in root.iter()} - REMOTE_VIEWS):
                problems.append(f"{path.relative_to(app)}: <{tag}> is not allowed in a widget")
    for path in sorted(app.rglob("*.java")):
        code = re.sub(r'//.*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"', "", path.read_text())
        if "->" in code or "::" in code:
            problems.append(f"{path.relative_to(app)}: lambdas and method references do not compile here; "
                            "use an anonymous class")
    return problems


def data_problems(raw):
    if len(raw) > 64 * 1024:
        return ["data: larger than 64 KB"]
    try:
        d = json.loads(raw)
    except ValueError as e:
        return [f"data: not JSON ({e}); is a login page answering?"]
    if not isinstance(d, dict):
        return ["data: the top level must be an object"]
    problems = []
    if type(d.get("updated")) is not int or not 1.5e9 < d["updated"] < time.time() + 600:
        problems.append("data: updated must be a Unix time in whole seconds, not in the future")
    if not d.get("big") and not d.get("rows"):
        problems.append("data: needs big or rows")
    for key in ("title", "big", "caption"):
        if not isinstance(d.get(key, ""), str):
            problems.append(f"data: {key} must be a string")
    if d.get("tone", "") not in TONES:
        problems.append("data: tone must be ok, warn, bad or muted")
    stale = d.get("stale_minutes", 180)
    if type(stale) is not int or stale < 1:
        problems.append("data: stale_minutes must be a positive whole number")
    rows = d.get("rows", [])
    if not isinstance(rows, list):
        return problems + ["data: rows must be a list"]
    for i, row in enumerate(rows):
        if not isinstance(row, dict) or not all(isinstance(row.get(k), str) for k in ("label", "value")):
            problems.append(f"data: rows[{i}] needs string label and value")
        elif row.get("tone", "") not in TONES:
            problems.append(f"data: rows[{i}].tone must be ok, warn, bad or muted")
    return problems


def report(problems):
    if problems:
        die("\n".join(problems))


def cmd_check(args):
    config = load(args.id)
    if config.get("id") != args.id:
        die("widget.json: id must match the project folder")
    report(config_problems(config) + source_problems(project_dir(args.id) / "app"))
    if config["url"].startswith("http://"):
        print("WARNING: plain http; use it only for an address reached through the VPN")
    print("ok")


def cmd_check_data(args):
    if args.source.startswith(("http://", "https://")):
        import ssl
        context = ssl.create_default_context()
        if args.ca:
            context.load_verify_locations(args.ca)
        try:
            with urllib.request.urlopen(args.source, timeout=15, context=context) as response:
                raw = response.read(65 * 1024)
        except OSError as e:
            die(f"data: {args.source}: {e}")
    else:
        raw = Path(args.source).read_bytes()
    report(data_problems(raw))
    print("ok")


# Build

def res_string(text):
    text = text.replace("\\", "\\\\").replace("'", "\\'").replace('"', '\\"')
    if text[:1] in ("@", "?"):
        text = "\\" + text
    return escape(text)


def generate(config, app):
    """Turn widget.json into resources inside a build copy of the project."""
    width, height = config["cells"]
    values = {
        "PACKAGE": f"hermes.widget.{config['id']}",
        "CELLS_W": width,
        "CELLS_H": height,
        "MIN_WIDTH": 70 * width - 30,
        "MIN_HEIGHT": 70 * height - 30,
    }
    for path in (app / "AndroidManifest.xml", app / "res/xml/widget_info.xml"):
        text = path.read_text()
        for key, value in values.items():
            text = text.replace(f"@@{key}@@", str(value))
        path.write_text(text)
    strings = {
        "app_name": config["label"],
        "description": config["description"],
        "refresh": "Refresh",
        "url": config["url"],
        "tap": config.get("tap") or "",
    }
    lines = [f'    <string name="{k}" translatable="false" formatted="false">{res_string(v)}</string>' for k, v in strings.items()]
    (app / "res/values/generated.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n' + "\n".join(lines)
        + f'\n    <integer name="refresh_minutes">{config["refresh_minutes"]}</integer>\n</resources>\n')
    url = urlsplit(config["url"])
    anchors = '<certificates src="system" />'
    if config.get("ca"):
        (app / "res/raw").mkdir(exist_ok=True)
        shutil.copyfile(config["ca"], app / "res/raw/private_ca.pem")
        anchors += '<certificates src="@raw/private_ca" />'
    (app / "res/xml/network.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<network-security-config>\n'
        '    <base-config cleartextTrafficPermitted="false" />\n'
        f'    <domain-config cleartextTrafficPermitted="{str(url.scheme == "http").lower()}">\n'
        f'        <domain includeSubdomains="false">{escape(url.hostname)}</domain>\n'
        f'        <trust-anchors>{anchors}</trust-anchors>\n'
        '    </domain-config>\n</network-security-config>\n')


def signing_key(tools):
    """One key signs every widget, so updates install over the old version."""
    keystore, password = WORK / "signing.p12", WORK / "signing.pass"
    if keystore.exists() and password.exists():
        return keystore, password
    if keystore.exists() or password.exists():
        die(f"signing key is incomplete in {WORK}; restore both files from backup")
    WORK.mkdir(parents=True, exist_ok=True)
    with os.fdopen(os.open(password, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as f:
        f.write(secrets.token_urlsafe(32))
    try:
        run(tools["keytool"], "-genkeypair", "-keystore", keystore, "-storetype", "PKCS12",
            "-storepass:file", password, "-alias", "widget", "-keyalg", "RSA", "-keysize", "3072",
            "-validity", "10000", "-dname", "CN=Hermes widgets")
    except SystemExit:
        password.unlink()
        raise
    keystore.chmod(0o600)
    return keystore, password


def cmd_build(args):
    cmd_check(args)
    tools, missing = toolchain()
    if missing:
        die(f"toolchain is missing {', '.join(missing)}; run setup")
    config = load(args.id)
    project = project_dir(args.id)
    version = int(time.time() // 60)
    out = project / "out"
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir()
    app = out / "app"
    shutil.copytree(project / "app", app)
    generate(config, app)

    run(tools["aapt2"], "compile", "--dir", app / "res", "-o", out / "res.zip")
    run(tools["aapt2"], "link", "-o", out / "raw.apk", "-I", tools["android_jar"],
        "--manifest", app / "AndroidManifest.xml", "--java", out / "gen",
        "--custom-package", "hermes.widget",
        "--min-sdk-version", MIN_API, "--target-sdk-version", API,
        "--version-code", version, "--version-name", time.strftime("%Y.%m.%d.%H%M"),
        out / "res.zip")
    run(tools["javac"], "-nowarn", "-Xlint:-options", "-encoding", "UTF-8", "-source", "8", "-target", "8",
        "-bootclasspath", tools["android_jar"], "-d", out / "classes",
        *sorted((app / "src").rglob("*.java")), *sorted((out / "gen").rglob("*.java")))
    (out / "dex").mkdir()
    run(tools["java"], "-cp", tools["d8"], "com.android.tools.r8.D8", "--release",
        "--lib", tools["android_jar"], "--min-api", MIN_API, "--output", out / "dex",
        *sorted((out / "classes").rglob("*.class")))
    with zipfile.ZipFile(out / "raw.apk", "a", zipfile.ZIP_DEFLATED) as apk:
        apk.write(out / "dex/classes.dex", "classes.dex")
    run(tools["zipalign"], "-f", "4", out / "raw.apk", out / "aligned.apk")
    keystore, password = signing_key(tools)
    signed = out / f"{args.id}.apk"
    run(tools["java"], "-jar", tools["apksigner"], "sign", "--ks", keystore,
        "--ks-pass", f"file:{password}", "--out", signed, out / "aligned.apk")
    run(tools["java"], "-jar", tools["apksigner"], "verify", signed)

    # Hermes may always send files from this folder as chat attachments.
    documents = HERMES_HOME / "cache/documents"
    documents.mkdir(parents=True, exist_ok=True)
    final = documents / f"{args.id}-{version}.apk"
    shutil.copyfile(signed, final)
    print(json.dumps({
        "apk": str(final),
        "package": f"hermes.widget.{args.id}",
        "version_code": version,
        "size_kb": final.stat().st_size // 1024,
        "sha256": hashlib.sha256(final.read_bytes()).hexdigest(),
    }, indent=2))


def cells(text):
    match = re.fullmatch(r"([2-6])x([1-6])", text)
    if not match:
        raise argparse.ArgumentTypeError("use WIDTHxHEIGHT, such as 2x2 or 4x1")
    return [int(match[1]), int(match[2])]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("setup", help="install the JDK and Android build tools")
    p.add_argument("--accept-licenses", action="store_true")
    p.set_defaults(run=cmd_setup)
    p = sub.add_parser("new", help="create a widget project")
    p.add_argument("id")
    p.add_argument("--label", required=True)
    p.add_argument("--url", required=True, help="where the phone fetches the data document")
    p.add_argument("--description", default="")
    p.add_argument("--tap", default="", help="address to open on tap")
    p.add_argument("--refresh", type=int, default=30, help="minutes, 15 or more")
    p.add_argument("--cells", type=cells, default=[2, 2])
    p.add_argument("--ca", default="", help="PEM file of a private CA that signs the url's certificate")
    p.set_defaults(run=cmd_new)
    p = sub.add_parser("check", help="check a project without building")
    p.add_argument("id")
    p.set_defaults(run=cmd_check)
    p = sub.add_parser("check-data", help="check a data document, by file or address")
    p.add_argument("source")
    p.add_argument("--ca", default="")
    p.set_defaults(run=cmd_check_data)
    p = sub.add_parser("build", help="build a signed APK")
    p.add_argument("id")
    p.set_defaults(run=cmd_build)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
