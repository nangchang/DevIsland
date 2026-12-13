#!/usr/bin/env python3
"""Regression tests for devisland_bridge.py event-allow-list normalization."""

import json
import os
import unittest
from pathlib import Path
from unittest.mock import patch

from devisland_bridge import (
    _FALLBACK_PASSIVE_EVENTS,
    _normalize_event,
    _PASSIVE_EVENTS_NORMALIZED,
    PASSIVE_EVENTS,
    enrich_payload,
    event_name,
    final_output,
    prefilter_response,
)

_MANIFEST_PATH = Path(__file__).parent / "hook_events.json"


class TestNormalizeEvent(unittest.TestCase):
    def test_lowercase_passthrough(self):
        self.assertEqual(_normalize_event("permissionrequest"), "permissionrequest")

    def test_strips_underscores(self):
        self.assertEqual(_normalize_event("permission_request"), "permissionrequest")

    def test_strips_hyphens(self):
        self.assertEqual(_normalize_event("pre-tool-use"), "pretooluse")

    def test_case_insensitive(self):
        self.assertEqual(_normalize_event("PermissionRequest"), "permissionrequest")
        self.assertEqual(_normalize_event("PERMISSIONREQUEST"), "permissionrequest")


class TestPassiveEventsNormalized(unittest.TestCase):
    """Regression: lower/mixed-case event names must not be suppressed by the bridge."""

    def _is_passive(self, raw_name: str) -> bool:
        return _normalize_event(raw_name) in _PASSIVE_EVENTS_NORMALIZED

    # Lower-case variants (the bug scenario from issue #235)
    def test_lowercase_permissionrequest_is_passive(self):
        self.assertTrue(self._is_passive("permissionrequest"))

    def test_lowercase_sessionstart_is_passive(self):
        self.assertTrue(self._is_passive("sessionstart"))

    def test_lowercase_pretooluse_is_passive(self):
        self.assertTrue(self._is_passive("pretooluse"))

    def test_lowercase_elicitation_is_passive(self):
        self.assertTrue(self._is_passive("elicitation"))

    # Canonical-case variants must still pass
    def test_canonical_permissionrequest_is_passive(self):
        self.assertTrue(self._is_passive("PermissionRequest"))

    def test_canonical_pretooluse_is_passive(self):
        self.assertTrue(self._is_passive("PreToolUse"))

    # Separator variants
    def test_underscore_variant_is_passive(self):
        self.assertTrue(self._is_passive("permission_request"))

    def test_hyphen_variant_is_passive(self):
        self.assertTrue(self._is_passive("pre-tool-use"))

    # Non-passive events must still be suppressed
    def test_unknown_event_is_not_passive(self):
        self.assertFalse(self._is_passive("SomeRandomEvent"))

    def test_empty_string_is_not_passive(self):
        self.assertFalse(self._is_passive(""))


class TestPrefilterResponse(unittest.TestCase):
    def test_manifest_event_continues_to_terminal_detection(self):
        self.assertIsNone(prefilter_response("SessionStart"))

    def test_separator_variant_continues_to_terminal_detection(self):
        self.assertIsNone(prefilter_response("pre-tool-use"))

    def test_unknown_event_is_suppressed_before_terminal_detection(self):
        self.assertEqual(
            prefilter_response("SomeRandomEvent"),
            '{"continue":true,"suppressOutput":true}',
        )


class TestFinalOutputNormalized(unittest.TestCase):
    """Regression: final_output must route correctly regardless of event name case."""

    def test_permissionrequest_approved_claude(self):
        out = final_output(event="permissionrequest", decision="approved", provider_output=None, cli_source="claude")
        self.assertEqual(out.get("hookSpecificOutput", {}).get("hookEventName"), "PermissionRequest")
        self.assertEqual(out["hookSpecificOutput"]["decision"]["behavior"], "allow")

    def test_permissionrequest_denied_claude(self):
        out = final_output(event="permissionrequest", decision="denied", provider_output=None, cli_source="claude")
        self.assertEqual(out["hookSpecificOutput"]["decision"]["behavior"], "deny")

    def test_PermissionRequest_canonical_still_works(self):
        """Canonical-case must also work since main() normalizes before calling."""
        out = final_output(event="permissionrequest", decision="approved", provider_output=None, cli_source="claude")
        self.assertIn("hookSpecificOutput", out)

    def test_beforetool_approved_gemini(self):
        out = final_output(event="beforetool", decision="approved", provider_output=None, cli_source="gemini")
        self.assertEqual(out, {"decision": "allow"})

    def test_beforetool_denied_gemini(self):
        out = final_output(event="beforetool", decision="denied", provider_output=None, cli_source="gemini")
        self.assertEqual(out["decision"], "deny")
        self.assertIn("reason", out)

    def test_pretooluse_pass_antigravity_delegates_with_allow(self):
        out = final_output(event="pretooluse", decision="pass", provider_output=None, cli_source="antigravity")
        self.assertEqual(out, {"decision": "allow"})

    def test_pretooluse_approved_antigravity_auto_approves(self):
        out = final_output(event="pretooluse", decision="approved", provider_output=None, cli_source="antigravity")
        self.assertEqual(out, {"decision": "auto_approve"})

    def test_pretooluse_denied_antigravity_denies(self):
        out = final_output(event="pretooluse", decision="denied", provider_output=None, cli_source="antigravity")
        self.assertEqual(out["decision"], "deny")
        self.assertIn("reason", out)

    def test_pretooluse_fallback_deny_antigravity_denies(self):
        out = final_output(event="pretooluse", decision="deny", provider_output=None, cli_source="antigravity")
        self.assertEqual(out["decision"], "deny")
        self.assertIn("reason", out)

    def test_pretooluse_denied_codex(self):
        out = final_output(event="pretooluse", decision="denied", provider_output=None, cli_source="codex")
        self.assertEqual(out["hookSpecificOutput"]["permissionDecision"], "deny")

    def test_userpromptsubmit_denied_claude(self):
        out = final_output(event="userpromptsubmit", decision="denied", provider_output=None, cli_source="claude")
        self.assertEqual(out["decision"], "block")

    def test_elicitation_denied_claude(self):
        out = final_output(event="elicitation", decision="denied", provider_output=None, cli_source="claude")
        self.assertEqual(out["hookSpecificOutput"]["action"], "decline")


class TestAntigravityPayloadNormalization(unittest.TestCase):
    def test_pretooluse_payload_is_normalized_for_dev_island(self):
        payload = {
            "conversationId": "ec33ebf9-0cba-4100-8142-c61503f6c587",
            "workspacePaths": ["/workspace/project"],
            "toolCall": {
                "name": "run_command",
                "args": {
                    "CommandLine": "npm test",
                    "Cwd": "/workspace/project",
                },
            },
        }

        enriched = enrich_payload(payload, "antigravity", "PreToolUse")

        self.assertEqual(enriched["hook_event_name"], "PreToolUse")
        self.assertEqual(enriched["session_id"], "ec33ebf9-0cba-4100-8142-c61503f6c587")
        self.assertEqual(enriched["tool_name"], "run_command")
        self.assertEqual(enriched["tool_input"]["CommandLine"], "npm test")
        self.assertEqual(enriched["cwd"], "/workspace/project")
        self.assertEqual(event_name(enriched), "PreToolUse")

    def test_lifecycle_event_arg_sets_hook_event_name(self):
        payload = {
            "conversationId": "ec33ebf9-0cba-4100-8142-c61503f6c587",
            "initialNumSteps": 10,
            "workspacePaths": ["/workspace/project"],
        }

        enriched = enrich_payload(payload, "antigravity", "PreInvocation")

        self.assertEqual(enriched["hook_event_name"], "PreInvocation")
        self.assertEqual(enriched["session_id"], "ec33ebf9-0cba-4100-8142-c61503f6c587")
        self.assertEqual(enriched["cwd"], "/workspace/project")

    def test_camel_case_hook_event_name_and_empty_cwd_fallback(self):
        payload = {
            "hookEventName": "SessionStart",
            "conversationId": "root-1",
            "rootConversationId": "root-1",
            "cwd": "",
            "workspacePaths": ["/workspace/project"],
        }

        enriched = enrich_payload(payload, "antigravity")

        self.assertEqual(enriched["hook_event_name"], "SessionStart")
        self.assertEqual(enriched["session_id"], "root-1")
        self.assertNotIn("parent_session_id", enriched)
        self.assertEqual(enriched["cwd"], "/workspace/project")

    def test_subagent_root_conversation_id_maps_to_parent_session_id(self):
        payload = {
            "hookEventName": "PreToolUse",
            "conversationId": "child-1",
            "rootConversationId": "root-1",
            "cwd": "/workspace/project",
            "toolCall": {"id": "toolu_01", "name": "read_file", "args": {"Path": "/workspace/project/a.py"}},
        }

        enriched = enrich_payload(payload, "antigravity")

        self.assertEqual(enriched["session_id"], "child-1")
        self.assertEqual(enriched["parent_session_id"], "root-1")
        self.assertEqual(enriched["tool_name"], "read_file")

    def test_infer_event_distinguishes_posttooluse_and_stop_without_event_arg(self):
        post_tool = enrich_payload(
            {
                "conversationId": "s1",
                "toolCall": {"id": "toolu_01", "name": "run_command", "args": {"CommandLine": "ls"}},
                "result": "file.txt",
                "error": "",
            },
            "antigravity",
        )
        self.assertEqual(post_tool["hook_event_name"], "PostToolUse")

        stop = enrich_payload(
            {
                "conversationId": "s1",
                "terminationReason": "NO_TOOL_CALL",
                "error": "",
                "fullyIdle": True,
            },
            "antigravity",
        )
        self.assertEqual(stop["hook_event_name"], "Stop")


class TestCodexApprovalOwnership(unittest.TestCase):
    def test_explicit_codex_owner_is_forwarded(self):
        with patch.dict(os.environ, {"DEVISLAND_CODEX_APPROVAL_OWNER": "codex"}, clear=False):
            enriched = enrich_payload({}, "codex", "PermissionRequest")

        self.assertEqual(enriched["devisland_approval_owner"], "codex")

    def test_owner_is_not_forwarded_for_other_providers(self):
        with patch.dict(os.environ, {"DEVISLAND_CODEX_APPROVAL_OWNER": "codex"}, clear=False):
            enriched = enrich_payload({}, "claude", "PermissionRequest")

        self.assertNotIn("devisland_approval_owner", enriched)

    def test_provider_payload_cannot_spoof_owner(self):
        with patch.dict(os.environ, {"DEVISLAND_CODEX_APPROVAL_OWNER": ""}, clear=False):
            enriched = enrich_payload(
                {"devisland_approval_owner": "codex"},
                "codex",
                "PermissionRequest",
            )

        self.assertNotIn("devisland_approval_owner", enriched)


class TestHookEventsManifest(unittest.TestCase):
    """PASSIVE_EVENTS must stay in sync with hook_events.json."""

    def setUp(self):
        with open(_MANIFEST_PATH, encoding="utf-8") as fh:
            self._manifest = json.load(fh)

    def _all_installed_events(self) -> set[str]:
        """Union of active + lifecycle across all providers, plus _bridge_extras."""
        events: set[str] = set()
        for key, value in self._manifest.items():
            if key.startswith("_"):
                events.update(value)
            else:
                events.update(value.get("active", []))
                events.update(value.get("lifecycle", []))
        return events

    def _all_retired_events(self) -> set[str]:
        """Union of retired lists across all providers."""
        events: set[str] = set()
        for key, value in self._manifest.items():
            if not key.startswith("_"):
                events.update(value.get("retired", []))
        return events

    def test_passive_events_includes_all_manifest_events(self):
        """PASSIVE_EVENTS must contain every installed + bridge-extra event from the manifest."""
        required = self._all_installed_events()
        missing = required - set(PASSIVE_EVENTS)
        self.assertEqual(missing, set(), f"Events in manifest but not in PASSIVE_EVENTS: {missing}")

    def test_passive_events_no_extra_events(self):
        """PASSIVE_EVENTS must not contain events beyond what the manifest declares."""
        required = self._all_installed_events()
        extra = set(PASSIVE_EVENTS) - required
        self.assertEqual(extra, set(), f"Events in PASSIVE_EVENTS but not in manifest: {extra}")

    def test_truly_retired_events_not_in_passive_events(self):
        """Events retired by ALL providers (and not installed by any) must be suppressed."""
        passive_union = self._all_installed_events()
        retired_union = self._all_retired_events()
        # An event is only truly retired if no provider still installs it.
        truly_retired = retired_union - passive_union
        for event in truly_retired:
            self.assertNotIn(
                event, PASSIVE_EVENTS,
                f"Truly-retired event '{event}' must not be in PASSIVE_EVENTS",
            )

    def test_passive_events_matches_baseline(self):
        """Regression: PASSIVE_EVENTS must equal the pinned baseline set.

        Codex SubagentStart/SubagentStop were added so sub-agent lifecycle hooks
        reach the app; they are passive (non-approval) lifecycle events.
        """
        expected = frozenset({
            "PermissionRequest",
            "SessionStart",
            "SessionEnd",
            "Notification",
            "Stop",
            "PreToolUse",
            "PostToolUse",
            "PostToolUseFailure",
            "UserPromptSubmit",
            "Elicitation",
            "BeforeTool",
            "AfterAgent",
            "PreInvocation",
            "PostInvocation",
            "SubagentStart",
            "SubagentStop",
        })
        self.assertEqual(PASSIVE_EVENTS, expected)

    def test_fallback_matches_manifest(self):
        """The import-time fallback snapshot must not drift from the manifest.

        PASSIVE_EVENTS is manifest-derived when the file is present, so equality
        guarantees the hardcoded safety net stays in sync with hook_events.json.
        """
        self.assertEqual(_FALLBACK_PASSIVE_EVENTS, PASSIVE_EVENTS)


if __name__ == "__main__":
    unittest.main()
