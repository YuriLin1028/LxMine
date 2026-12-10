"""Run one private test command outside the public checkout. Requires Python 3.10+, Git and age."""
from pathlib import Path
import argparse
import io
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def program(name):
    path = shutil.which(name)
    require(path, "请先安装 " + name)
    return path


def request():
    keygen = program("age-keygen")
    folder = Path(tempfile.mkdtemp(prefix="lxmine-task-"))
    require(ROOT not in folder.resolve().parents, "请将临时目录设在仓库外")
    key = folder / "identity"
    subprocess.run([keygen, "-o", key], check=True, stderr=subprocess.PIPE)
    recipient = subprocess.check_output([keygen, "-y", key], text=True).strip()
    print("任务目录", folder)
    print("仅将以下公钥供所有者核对，私钥不得复制或上传。")
    print(recipient)


def run(directory, encrypted, command):
    age = program("age")
    git = program("git")
    folder = Path(directory).resolve(strict=True)
    key = folder / "identity"
    require(folder.parent == Path(tempfile.gettempdir()).resolve()
            and folder.name.startswith("lxmine-task-") and key.is_file()
            and not key.is_symlink(), "任务目录无效或已用过")
    require(ROOT not in folder.parents, "禁止在公开仓库内解锁")
    command = command[1:] if command and command[0] == "--" else command
    require(command, "必须指定本次验证命令")
    package = Path(encrypted).resolve(strict=True)
    require(ROOT not in package.parents and package.name.endswith(".age"), "请将授权文件放在仓库外")
    # A failed run also consumes the temporary identity. Never apply a patch in the checkout.
    try:
        data = subprocess.check_output([age, "-d", "-i", key, package])
    finally:
        key.unlink()
    require(data.startswith(b"diff --git "), "仅接受授权源码补丁")
    snapshot = subprocess.check_output([git, "-c", "core.autocrlf=false", "archive", "--format=zip", "HEAD"], cwd=ROOT)
    with tempfile.TemporaryDirectory(prefix="work-", dir=folder) as tmp:
        with zipfile.ZipFile(io.BytesIO(snapshot)) as archive:
            archive.extractall(tmp)
        # Git for Windows can export CRLF even for text=auto. The patch uses LF.
        for name in archive.namelist():
            if name.endswith((".cjs", ".js", ".kt", ".ets", ".json5")):
                path = Path(tmp) / name
                content = path.read_bytes()
                if b"\r\n" in content:
                    path.write_bytes(content.replace(b"\r\n", b"\n"))
        env = {k:v for k,v in os.environ.items() if not k.upper().startswith("GIT_")}
        env["GIT_CEILING_DIRECTORIES"] = str(folder)
        env["GIT_TERMINAL_PROMPT"] = "0"
        for opts in (["--check"], []):
            subprocess.run([git, "-c", "core.autocrlf=false", "apply", "--whitespace=nowarn", *opts, "-"],
                           input=data, cwd=tmp, env=env, capture_output=True, check=True)
        del data
        return subprocess.run(command, cwd=tmp, env=env).returncode


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="mode", required=True)
    sub.add_parser("request")
    job = sub.add_parser("run")
    job.add_argument("directory")
    job.add_argument("encrypted")
    job.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    try:
        if args.mode == "request":
            request()
        else:
            sys.exit(run(args.directory, args.encrypted, args.command))
    except subprocess.CalledProcessError:
        sys.exit("授权文件、依赖或版本校验失败。请核对版本并重新申请授权。")

