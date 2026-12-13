"""Structural checks for general-purpose GitHub runner prerequisites."""

from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[1]


class GitHubRunnerPrerequisitesTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        defaults_path = (
            ROOT
            / "ansible/roles/github_runner/defaults/main.yml"
        )
        cls.defaults = yaml.safe_load(defaults_path.read_text())
        tasks_path = ROOT / "ansible/roles/github_runner/tasks/main.yml"
        cls.tasks = yaml.safe_load(tasks_path.read_text())

    def test_build_and_container_tools_are_managed(self):
        packages = set(self.defaults["github_runner_packages"])
        self.assertTrue({"build-essential", "python3"}.issubset(packages))

    def test_headless_chromium_runtime_is_managed(self):
        packages = set(self.defaults["github_runner_browser_packages"])
        self.assertTrue(
            {
                "xvfb",
                "fonts-noto-color-emoji",
                "fonts-unifont",
                "libfontconfig1",
                "libfreetype6",
                "xfonts-cyrillic",
                "xfonts-scalable",
                "fonts-liberation",
                "fonts-ipafont-gothic",
                "fonts-wqy-zenhei",
                "fonts-tlwg-loma-otf",
                "fonts-freefont-ttf",
                "libasound2t64",
                "libatk-bridge2.0-0t64",
                "libatk1.0-0t64",
                "libatspi2.0-0t64",
                "libcairo2",
                "libcups2t64",
                "libdbus-1-3",
                "libdrm2",
                "libgbm1",
                "libglib2.0-0t64",
                "libnspr4",
                "libnss3",
                "libpango-1.0-0",
                "libx11-6",
                "libxcb1",
                "libxcomposite1",
                "libxdamage1",
                "libxext6",
                "libxfixes3",
                "libxkbcommon0",
                "libxrandr2",
            }.issubset(packages)
        )

    def test_project_toolchains_remain_outside_the_host_role(self):
        packages = set(self.defaults["github_runner_packages"])
        packages.update(self.defaults["github_runner_browser_packages"])
        self.assertTrue(
            {"go", "golang-go", "nodejs", "npm", "playwright"}.isdisjoint(
                packages
            )
        )

    def test_package_install_uses_both_curated_lists(self):
        package_task = next(
            task
            for task in self.tasks
            if task.get("name") == "Install runner and headless browser prerequisites"
        )
        self.assertEqual(
            package_task["ansible.builtin.apt"]["name"],
            "{{ github_runner_packages + github_runner_browser_packages }}",
        )

    def test_docker_access_remains_on_runner_service_account(self):
        user_task = next(
            task
            for task in self.tasks
            if task.get("name") == "Create the runner service account with Docker access"
        )
        user = user_task["ansible.builtin.user"]
        self.assertEqual(user["groups"], ["docker"])
        self.assertTrue(user["append"])
        self.assertNotIn("sudo", user["groups"])


if __name__ == "__main__":
    unittest.main()
