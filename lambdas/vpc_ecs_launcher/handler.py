"""Start one in-VPC Airflow job task, with network placement the caller cannot set.

The Astro deployment cannot call ecs:RunTask itself: IAM has no condition key
for a task's subnets or security groups, so a dev identity allowed to run
tasks could attach the prod security group and reach the prod database. This
function holds those settings instead, from its own environment variables,
which Terraform sets per environment. The caller passes only what a step
varies: the image tag (a content digest), the command, non-credential environment variables, and
the startedBy key Airflow reattaches by.

The image is pinned on a copy of Terraform's own task definition revision
(BASE_TASK_DEFINITION), never the family's newest, so a stray revision cannot
carry forward and a Terraform apply is always the recovery.
"""

import os
import re

import boto3

CONTAINER = "job"
# The image tag CI pushes: the sha256 digest of the include/ tree the image
# holds (gp-data-platform, include/vpc_jobs/image_tag.py).
DIGEST = re.compile(r"[0-9a-f]{64}")
ALLOWED_KEYS = {"image_tag", "started_by", "command", "environment"}
# Returned by DescribeTaskDefinition, refused by RegisterTaskDefinition.
READ_ONLY = {
    "taskDefinitionArn",
    "revision",
    "status",
    "requiresAttributes",
    "compatibilities",
    "registeredAt",
    "registeredBy",
    "deregisteredAt",
}


def _ecs():
    return boto3.client("ecs")


def _validate(event):
    if not isinstance(event, dict):
        raise ValueError("event must be an object")
    unexpected = set(event) - ALLOWED_KEYS
    if unexpected:
        raise ValueError(f"unexpected keys: {sorted(unexpected)}; only {sorted(ALLOWED_KEYS)} are accepted")

    tag = event.get("image_tag")
    if not isinstance(tag, str) or not DIGEST.fullmatch(tag):
        raise ValueError(f"image_tag must be a 64-hex include/ digest, got {tag!r}")

    started_by = event.get("started_by")
    if not isinstance(started_by, str) or not 0 < len(started_by) <= 36:
        raise ValueError("started_by must be a non-empty string of at most 36 characters (ECS's limit)")

    command = event.get("command")
    if not isinstance(command, list) or not command or not all(isinstance(c, str) for c in command):
        raise ValueError("command must be a non-empty list of strings")

    environment = event.get("environment") or {}
    if not isinstance(environment, dict) or not all(
        isinstance(k, str) and isinstance(v, str) for k, v in environment.items()
    ):
        raise ValueError("environment must map strings to strings")
    # The task definition injects the connections; a caller must not replace them.
    if any(k.startswith("AIRFLOW_CONN_") for k in environment):
        raise ValueError("environment may not set AIRFLOW_CONN_* variables")
    return tag, started_by, command, environment


def _pinned_revision(ecs, base_arn, image):
    """A revision that is the base with only the job image changed."""
    base = ecs.describe_task_definition(taskDefinition=base_arn)["taskDefinition"]

    def as_pinned(revision):
        return {k: v for k, v in revision.items() if k not in READ_ONLY and k != "containerDefinitions"}

    # Reuse a revision registered from this base for this image, so steps of a
    # run (and later runs on the same pin) don't each add a revision.
    listed = ecs.list_task_definitions(familyPrefix=base["family"], status="ACTIVE", sort="DESC", maxResults=20)
    for arn in listed.get("taskDefinitionArns", []):
        if arn == base_arn:
            continue
        candidate = ecs.describe_task_definition(taskDefinition=arn)["taskDefinition"]
        images = [c["image"] for c in candidate["containerDefinitions"] if c["name"] == CONTAINER]
        others_match = [
            {**c, "image": None} for c in candidate["containerDefinitions"]
        ] == [{**c, "image": None} for c in base["containerDefinitions"]]
        if images == [image] and others_match and as_pinned(candidate) == as_pinned(base):
            return arn

    payload = as_pinned(base)
    payload["containerDefinitions"] = [
        {**c, "image": image} if c["name"] == CONTAINER else c for c in base["containerDefinitions"]
    ]
    return ecs.register_task_definition(**payload)["taskDefinition"]["taskDefinitionArn"]


def handler(event, context):
    tag, started_by, command, environment = _validate(event)
    ecs = _ecs()
    image = f"{os.environ['IMAGE_REPOSITORY']}:{tag}"
    task_definition = _pinned_revision(ecs, os.environ["BASE_TASK_DEFINITION"], image)

    container = {"name": CONTAINER, "command": command}
    if environment:
        container["environment"] = [{"name": k, "value": v} for k, v in environment.items()]

    response = ecs.run_task(
        cluster=os.environ["CLUSTER"],
        taskDefinition=task_definition,
        launchType="FARGATE",
        startedBy=started_by,
        networkConfiguration={
            "awsvpcConfiguration": {
                "subnets": os.environ["SUBNETS"].split(","),
                "securityGroups": [os.environ["SECURITY_GROUP"]],
                "assignPublicIp": "DISABLED",
            }
        },
        overrides={"containerOverrides": [container]},
    )
    if response.get("failures"):
        raise RuntimeError(f"RunTask failed: {response['failures']}")
    return {"task_arn": response["tasks"][0]["taskArn"]}
