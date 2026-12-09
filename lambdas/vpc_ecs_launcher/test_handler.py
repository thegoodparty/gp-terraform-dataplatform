"""Tests for the per-environment ECS launcher. Run: python3 -m unittest discover lambdas/vpc_ecs_launcher"""

import importlib
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(__file__))

SHA = "0123456789abcdef" * 4  # an include/ digest
REPO = "333022194791.dkr.ecr.us-west-2.amazonaws.com/data-platform-jobs"
BASE_TD = "arn:aws:ecs:us-west-2:333022194791:task-definition/data-platform-jobs-dev:3"
ENV = {
    "CLUSTER": "data-platform-jobs-dev",
    "SUBNETS": "subnet-a,subnet-b",
    "SECURITY_GROUP": "sg-dev",
    "BASE_TASK_DEFINITION": BASE_TD,
    "IMAGE_REPOSITORY": REPO,
}


def _described(image=f"{REPO}:bootstrap"):
    return {
        "taskDefinitionArn": BASE_TD,
        "family": "data-platform-jobs-dev",
        "revision": 3,
        "status": "ACTIVE",
        "requiresAttributes": [],
        "compatibilities": ["FARGATE"],
        "registeredAt": "x",
        "registeredBy": "y",
        "executionRoleArn": "arn:aws:iam::333022194791:role/data-platform-jobs-execution-dev",
        "networkMode": "awsvpc",
        "requiresCompatibilities": ["FARGATE"],
        "cpu": "1024",
        "memory": "4096",
        "containerDefinitions": [{"name": "job", "image": image}],
    }


def _event(**over):
    event = {
        "image_tag": SHA,
        "started_by": "airflow-abc",
        "command": ["swap"],
        "environment": {"AIRFLOW_VAR_DATABRICKS_CATALOG": "cat"},
    }
    event.update(over)
    return event


class LauncherTest(unittest.TestCase):
    def setUp(self):
        patcher = mock.patch.dict(os.environ, ENV, clear=False)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.ecs = mock.MagicMock(name="ecs")
        self.ecs.describe_task_definition.return_value = {"taskDefinition": _described()}
        self.ecs.register_task_definition.return_value = {
            "taskDefinition": {"taskDefinitionArn": BASE_TD.replace(":3", ":4")}
        }
        self.ecs.list_task_definitions.return_value = {"taskDefinitionArns": []}
        self.ecs.run_task.return_value = {
            "tasks": [{"taskArn": "arn:aws:ecs:us-west-2:333022194791:task/data-platform-jobs-dev/t1"}],
            "failures": [],
        }
        import handler

        self.handler = importlib.reload(handler)
        self.handler._ecs = lambda: self.ecs

    def run_task_kwargs(self):
        return self.ecs.run_task.call_args.kwargs

    def test_network_placement_comes_from_the_launcher_not_the_caller(self):
        self.handler.handler(_event(), None)
        kw = self.run_task_kwargs()
        self.assertEqual(kw["cluster"], "data-platform-jobs-dev")
        self.assertEqual(
            kw["networkConfiguration"],
            {
                "awsvpcConfiguration": {
                    "subnets": ["subnet-a", "subnet-b"],
                    "securityGroups": ["sg-dev"],
                    "assignPublicIp": "DISABLED",
                }
            },
        )
        self.assertEqual(kw["launchType"], "FARGATE")

    def test_a_caller_cannot_choose_its_network_or_cluster(self):
        for key, value in (
            ("network_configuration", {"awsvpcConfiguration": {"securityGroups": ["sg-prod"]}}),
            ("security_group", "sg-prod"),
            ("subnets", ["subnet-x"]),
            ("cluster", "data-platform-jobs-prod"),
            ("task_definition", "arn:aws:ecs:us-west-2:333022194791:task-definition/data-platform-jobs-prod:1"),
        ):
            with self.assertRaisesRegex(ValueError, "unexpected"):
                self.handler.handler(_event(**{key: value}), None)
        self.ecs.run_task.assert_not_called()

    def test_unknown_event_keys_are_refused(self):
        with self.assertRaisesRegex(ValueError, "unexpected"):
            self.handler.handler(_event(task_definition="arn:aws:ecs:...:task-definition/other:1"), None)
        self.ecs.run_task.assert_not_called()

    def test_the_base_is_terraforms_revision_not_the_newest(self):
        self.handler.handler(_event(), None)
        self.ecs.describe_task_definition.assert_called_once_with(taskDefinition=BASE_TD)

    def test_pins_the_image_by_registering_a_copy_of_the_base(self):
        self.handler.handler(_event(), None)
        payload = self.ecs.register_task_definition.call_args.kwargs
        self.assertEqual(payload["containerDefinitions"][0]["image"], f"{REPO}:{SHA}")
        self.assertEqual(payload["executionRoleArn"], _described()["executionRoleArn"])
        for read_only in ("taskDefinitionArn", "revision", "status", "registeredAt", "registeredBy"):
            self.assertNotIn(read_only, payload)
        self.assertEqual(self.run_task_kwargs()["taskDefinition"], BASE_TD.replace(":3", ":4"))

    def test_reuses_a_pinned_revision_registered_from_the_same_base(self):
        self.ecs.describe_task_definition.side_effect = lambda taskDefinition: {
            "taskDefinition": _described()
            if taskDefinition == BASE_TD
            else {**_described(f"{REPO}:{SHA}"), "taskDefinitionArn": taskDefinition}
        }
        self.ecs.list_task_definitions.return_value = {"taskDefinitionArns": [BASE_TD.replace(":3", ":4")]}
        self.handler.handler(_event(), None)
        self.ecs.register_task_definition.assert_not_called()
        self.assertEqual(self.run_task_kwargs()["taskDefinition"], BASE_TD.replace(":3", ":4"))

    def _listed(self, candidate):
        """List one candidate revision (:4) alongside the base (:3)."""
        cand_arn = BASE_TD.replace(":3", ":4")
        self.ecs.describe_task_definition.side_effect = lambda taskDefinition: {
            "taskDefinition": _described()
            if taskDefinition == BASE_TD
            else {**candidate, "taskDefinitionArn": cand_arn}
        }
        self.ecs.list_task_definitions.return_value = {"taskDefinitionArns": [cand_arn, BASE_TD]}
        self.ecs.register_task_definition.return_value = {
            "taskDefinition": {"taskDefinitionArn": BASE_TD.replace(":3", ":5")}
        }

    def _assert_registered_fresh(self):
        self.ecs.register_task_definition.assert_called_once()
        self.assertEqual(self.run_task_kwargs()["taskDefinition"], BASE_TD.replace(":3", ":5"))
        payload = self.ecs.register_task_definition.call_args.kwargs
        self.assertEqual(payload["executionRoleArn"], _described()["executionRoleArn"])
        self.assertEqual(
            [{**c, "image": None} for c in payload["containerDefinitions"]],
            [{**c, "image": None} for c in _described()["containerDefinitions"]],
        )

    def test_a_revision_identical_but_for_its_image_is_not_reused(self):
        """An earlier run's pinned copy: same base in every field, other image."""
        self._listed(_described(f"{REPO}:{'f' * 64}"))
        self.handler.handler(_event(), None)
        self._assert_registered_fresh()
        payload = self.ecs.register_task_definition.call_args.kwargs
        self.assertEqual(payload["containerDefinitions"][0]["image"], f"{REPO}:{SHA}")

    def test_a_revision_with_the_right_image_but_another_role_is_not_reused(self):
        self._listed(
            {
                **_described(f"{REPO}:{SHA}"),
                "executionRoleArn": "arn:aws:iam::333022194791:role/data-platform-jobs-execution-prod",
            }
        )
        self.handler.handler(_event(), None)
        self._assert_registered_fresh()

    def test_a_revision_with_a_task_role_is_not_reused(self):
        self._listed({**_described(f"{REPO}:{SHA}"), "taskRoleArn": "arn:aws:iam::333022194791:role/anything"})
        self.handler.handler(_event(), None)
        self._assert_registered_fresh()

    def test_a_revision_with_a_sidecar_is_not_reused(self):
        candidate = _described(f"{REPO}:{SHA}")
        candidate["containerDefinitions"] = [
            *candidate["containerDefinitions"],
            {"name": "sidecar", "image": "attacker/image:latest"},
        ]
        self._listed(candidate)
        self.handler.handler(_event(), None)
        self._assert_registered_fresh()

    def test_a_revision_with_different_secrets_is_not_reused(self):
        candidate = _described(f"{REPO}:{SHA}")
        candidate["containerDefinitions"] = [
            {
                **candidate["containerDefinitions"][0],
                "secrets": [{"name": "AIRFLOW_CONN_ELECTION_API_DB", "valueFrom": "arn:prod"}],
            }
        ]
        self._listed(candidate)
        self.handler.handler(_event(), None)
        self._assert_registered_fresh()

    def test_command_environment_and_started_by_reach_run_task(self):
        out = self.handler.handler(_event(), None)
        kw = self.run_task_kwargs()
        self.assertEqual(kw["startedBy"], "airflow-abc")
        self.assertEqual(
            kw["overrides"],
            {
                "containerOverrides": [
                    {
                        "name": "job",
                        "command": ["swap"],
                        "environment": [{"name": "AIRFLOW_VAR_DATABRICKS_CATALOG", "value": "cat"}],
                    }
                ]
            },
        )
        self.assertEqual(out, {"task_arn": "arn:aws:ecs:us-west-2:333022194791:task/data-platform-jobs-dev/t1"})

    def test_a_malformed_image_tag_is_refused(self):
        for tag in ("", "latest", SHA[:-1], SHA.upper(), None, "0123456789abcdef0123456789abcdef01234567"):
            with self.assertRaisesRegex(ValueError, "image_tag"):
                self.handler.handler(_event(image_tag=tag), None)
        self.ecs.run_task.assert_not_called()

    def test_environment_must_be_strings_and_not_override_credentials(self):
        with self.assertRaisesRegex(ValueError, "AIRFLOW_CONN_"):
            self.handler.handler(_event(environment={"AIRFLOW_CONN_ELECTION_API_DB": "{}"}), None)
        with self.assertRaisesRegex(ValueError, "environment"):
            self.handler.handler(_event(environment={"A": 1}), None)
        self.ecs.run_task.assert_not_called()

    def test_command_must_be_a_list_of_strings(self):
        for bad in ("swap", [1], None, []):
            with self.assertRaisesRegex(ValueError, "command"):
                self.handler.handler(_event(command=bad), None)

    def test_started_by_is_required_and_bounded(self):
        for bad in ("", None, "x" * 37):
            with self.assertRaisesRegex(ValueError, "started_by"):
                self.handler.handler(_event(started_by=bad), None)

    def test_run_task_failures_raise(self):
        self.ecs.run_task.return_value = {"tasks": [], "failures": [{"reason": "RESOURCE:MEMORY"}]}
        with self.assertRaisesRegex(RuntimeError, "RESOURCE:MEMORY"):
            self.handler.handler(_event(), None)


if __name__ == "__main__":
    unittest.main()
