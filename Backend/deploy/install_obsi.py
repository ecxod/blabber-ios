"""Install the reviewed source on obsi. Run as root; supply the key outside the checkout."""

import argparse
import grp
import json
import os
from pathlib import Path
import pwd
import secrets
import shutil
import subprocess
import time


def command(*args):
    subprocess.run(args, check=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--key-file", required=True)
    parser.add_argument("--get-pip", required=True)
    args = parser.parse_args()
    if os.getuid() != 0:
        raise SystemExit("Run this installer as root on obsi")
    os.umask(0o077)
    source = Path(__file__).resolve().parents[1]
    root = Path("/opt/xmpp-push")
    config_dir = Path("/etc/xmpp-push")
    main_config = Path("/etc/prosody/prosody.cfg.lua")
    host_config = Path("/etc/prosody/conf.d/xmpp.de.cfg.lua")
    component_config = Path("/etc/prosody/conf.d/component_push_xmpp-de.cfg.lua")
    site = Path("/etc/apache2/sites-available/push.xmpp.de.conf")
    enabled_site = Path("/etc/apache2/sites-enabled/push.xmpp.de.conf")
    if "Devuan" not in Path("/etc/os-release").read_text():
        raise SystemExit("This installer is specific to the reviewed Devuan/SysV obsi host")
    backup = Path("/var/backups/xmpp-push", time.strftime("%Y%m%d-%H%M%S"))
    backup.mkdir(parents=True, mode=0o700)
    originals = {}
    for path in (main_config, host_config, component_config, site):
        originals[path] = path.read_bytes() if path.exists() else None
        if path.exists():
            shutil.copy2(path, backup / path.name)
    previously_enabled = enabled_site.exists()
    try:
        pwd.getpwnam("xmpp-push")
    except KeyError:
        command("useradd", "--system", "--home-dir", "/var/lib/xmpp-push", "--shell", "/usr/sbin/nologin", "xmpp-push")
    user = pwd.getpwnam("xmpp-push")
    group = grp.getgrnam("xmpp-push").gr_gid
    for path in (root, config_dir, config_dir / "keys", Path("/var/lib/xmpp-push"), Path("/var/log/xmpp-push")):
        path.mkdir(parents=True, exist_ok=True)
        os.chmod(path, 0o750)
        os.chown(path, user.pw_uid if str(path).startswith(("/var/lib/", "/var/log/")) else 0, group)
    for name in ("gateway.py", "requirements.txt"):
        shutil.copy2(source / name, root / name)
        os.chmod(root / name, 0o644)
    python = root / "venv/bin/python"
    if not python.exists():
        command("python3", "-m", "venv", "--without-pip", str(root / "venv"))
        command(str(python), args.get_pip, "--disable-pip-version-check", "--quiet")
    command(str(python), "-m", "pip", "install", "--disable-pip-version-check", "--quiet", "-r", str(root / "requirements.txt"))
    # The venv contains public executable code, not credentials; the service must traverse it.
    command("chmod", "-R", "a+rX", str(root / "venv"))
    # Test the deployed code before activating any host configuration.
    command(str(python), "-m", "py_compile", str(root / "gateway.py"))
    secret_file = config_dir / "component.secret"
    if not secret_file.exists():
        secret_file.write_text(secrets.token_urlsafe(48))
    os.chmod(secret_file, 0o600)
    component_secret = secret_file.read_text().strip()
    key_path = config_dir / "keys/AuthKey_BJ95STSHV2.p8"
    if Path(args.key_file).resolve() != key_path.resolve():
        shutil.copyfile(args.key_file, key_path)
    os.chown(key_path, 0, group)
    os.chmod(key_path, 0o640)
    config = json.loads((source / "deploy/config.example.json").read_text())
    config["component_secret"] = component_secret
    gateway_config = config_dir / "config.json"
    gateway_config.write_text(json.dumps(config, indent=2) + "\n")
    os.chown(gateway_config, 0, group)
    os.chmod(gateway_config, 0o640)
    plugin_dir = Path("/var/lib/prosody/custom_plugins")
    plugin_dir.mkdir(parents=True, exist_ok=True)
    original_plugins = {}
    for path in (source / "prosody").glob("*.lua"):
        destination = plugin_dir / path.name
        original_plugins[destination] = destination.read_bytes() if destination.exists() else None
        if destination.exists():
            shutil.copy2(destination, backup / path.name)
        shutil.copy2(path, destination)
        os.chmod(destination, 0o644)
        command("luac5.4", "-p", str(destination))
    activated = False
    try:
        text = main_config.read_text()
        if "-- BEGIN xmpp-push local component" not in text:
            if any(line.lstrip().startswith(("component_ports", "component_interfaces")) for line in text.splitlines()):
                raise RuntimeError("An existing component listener needs manual integration")
            text = ('-- BEGIN xmpp-push local component\ncomponent_ports = { 5347 };\n'
                    'component_interfaces = { "127.0.0.1" };\n-- END xmpp-push local component\n\n' + text)
        include = 'Include "conf.d/component_push_xmpp-de.cfg.lua";'
        if include not in text:
            text += "\n" + include + "\n"
        main_config.write_text(text)
        text = host_config.read_text()
        if '"xmpp_de_push"' not in text:
            text = text.replace("modules_enabled = {", 'modules_enabled = {\n        "xmpp_de_push";', 1)
        host_config.write_text(text)
        component_config.write_text('Component "push.xmpp.de"\n    component_secret = ' + json.dumps(component_secret) + ';\n')
        os.chown(component_config, 0, grp.getgrnam("prosody").gr_gid)
        os.chmod(component_config, 0o640)
        shutil.copy2(source / "deploy/push.xmpp.de.conf", site)
        os.chmod(site, 0o644)
        if not previously_enabled:
            enabled_site.symlink_to(site)
        command("prosodyctl", "check", "config")
        command("apache2ctl", "configtest")
        shutil.copy2(source / "deploy/xmpp-push.init", "/etc/init.d/xmpp-push")
        os.chmod("/etc/init.d/xmpp-push", 0o755)
        shutil.copy2(source / "deploy/logrotate.conf", "/etc/logrotate.d/xmpp-push")
        command("service", "prosody", "reload")
        activated = True
        # A config reload does not activate newly declared hosts/modules by itself.
        command("prosodyctl", "shell", "config", "reload")
        command("prosodyctl", "shell", "host", "activate", "push.xmpp.de")
        command("prosodyctl", "shell", "module", "load", "xmpp_de_push", "xmpp.de")
        command("service", "apache2", "reload")
        command("update-rc.d", "xmpp-push", "defaults")
        command("service", "xmpp-push", "restart")
    except Exception:
        subprocess.run(["service", "xmpp-push", "stop"], check=False)
        for path, data in originals.items():
            if data is None:
                path.unlink(missing_ok=True)
            else:
                path.write_bytes(data)
        if not previously_enabled:
            enabled_site.unlink(missing_ok=True)
        for path, data in original_plugins.items():
            if data is None:
                path.unlink(missing_ok=True)
            else:
                path.write_bytes(data)
        if activated:
            subprocess.run(["service", "prosody", "reload"], check=False)
            subprocess.run(["service", "apache2", "reload"], check=False)
        raise
    print("Gateway installed; previous host configurations backed up in", backup)


if __name__ == "__main__":
    main()
