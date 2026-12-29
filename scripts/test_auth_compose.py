"""Check both server deployments with Docker Compose, without starting containers."""
import json
import os
from pathlib import Path
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[1]
STACKS = ("docker-compose-vm.yml", "elyrii_server/docker-compose.yml")
# WORKDIR of elyrii_server/Dockerfile and default AVATAR_UPLOAD_DIR of the server.
AVATAR_DIR = "/app/uploads/avatars"
VERIFICATION = {
    "REQUIRE_EMAIL_VERIFICATION": "true",
    "PUBLIC_URL": "https://api.example.test",
    "EMAIL_VERIFICATION_MAIL_WEBHOOK": "https://mail.example.test/activate",
    "EMAIL_VERIFICATION_MAIL_SECRET": "fixture-only",
}
SIGN_IN = {
    "GOOGLE_CLIENT_ID": "google.example.test",
    "GOOGLE_CLIENT_IDS": "google-ios.example.test,google-android.example.test",
    "APPLE_CLIENT_ID": "apple.example.test",
}


def render(stack, *, https=False, **settings):
    command = ["docker", "compose", "--env-file", os.devnull, "-f", stack]
    if https:
        command.extend(["-f", "docker-compose-auth-https.yml"])
    output = subprocess.check_output(
        [*command, "config", "--format", "json"],
        cwd=ROOT,
        env={"PATH": os.environ["PATH"], "HOME": str(Path.home()), **VERIFICATION, **settings},
    )
    return json.loads(output)


class AuthComposeTest(unittest.TestCase):
    def test_verification_settings(self):
        for stack in STACKS:
            for https in (False, True):
                with self.subTest(stack=stack, https=https):
                    server = render(stack, https=https)["services"]["server"]
                    for key, value in VERIFICATION.items():
                        self.assertEqual(server["environment"][key], value)

    def test_sign_in_client_ids(self):
        for stack in STACKS:
            with self.subTest(stack=stack):
                environment = render(stack, **SIGN_IN)["services"]["server"]["environment"]
                self.assertEqual({key: environment.get(key) for key in SIGN_IN}, SIGN_IN)

    def test_proxy_network_and_trusted_peers(self):
        for stack in STACKS:
            for settings in ({}, {"ELYRII_HTTPS_PREFIX": "10.60.80", "PASSWORD_RESET_TRUSTED_PROXY_IPS": "192.0.2.1"}):
                with self.subTest(stack=stack, settings=settings):
                    config = render(stack, https=True, **settings)
                    network = config["networks"]["auth_https"]
                    server = config["services"]["server"]
                    prefix = settings.get("ELYRII_HTTPS_PREFIX", "172.30.246")
                    self.assertEqual(network["name"], "elyrii_auth_https")
                    self.assertEqual(network["ipam"]["config"][0]["subnet"], f"{prefix}.0/29")
                    self.assertIn("elyrii_net", server["networks"])
                    self.assertEqual(server["networks"]["auth_https"]["ipv4_address"], f"{prefix}.3")
                    self.assertEqual(
                        server["environment"]["PASSWORD_RESET_TRUSTED_PROXY_IPS"],
                        f"{prefix}.2,192.0.2.1" if settings else f"{prefix}.2",
                    )

    def test_avatars_outlive_the_container(self):
        for stack in STACKS:
            for https in (False, True):
                with self.subTest(stack=stack, https=https):
                    server = render(stack, https=https)["services"]["server"]
                    # An anonymous volume has no source: a new container would not find it.
                    mounts = {
                        mount["target"]: (mount["type"], mount.get("source"), mount.get("read_only", False))
                        for mount in server.get("volumes", [])
                    }
                    self.assertEqual(mounts.get(AVATAR_DIR), ("volume", "avatar_data", False))


if __name__ == "__main__":
    unittest.main()
