## Check attribution through the private trajectory writer with local HTTP evidence.
import std/[base64, json, os, strutils, tempfiles]
import curly
import hive/[config, doctrine, training_capture]

proc run() =
  let dir = createTempDir("hive-capture-doctrine-", "")
  defer: removeDir(dir)
  let path = dir / "trajectory.jsonl"
  putEnv(CogameSaveTrajectoryUriEnv, "file://" & path)
  putEnv("COWORLD_EPISODE_ID", "synthetic-capture")
  putEnv("COWORLD_GAME_VERSION", "test")
  putEnv("COWORLD_SOURCE_REVISION", "local-fixture")
  let capture = newRuntimeCapture(defaultGameConfig(), "", "")
  doAssert capture != nil

  var raw = %*{"scouts": 40, "trail_gain": 20, "poach": 0, "spread": 50,
    "lay_food": 60, "lay_home": 30, "focus": [2, 3], "focus_weight": 70,
    "note": repeat("a", 139) & "🐜 more", "say": repeat("b", 31) & "🐜 more"}
  let installed = parseDoctrine($raw, defaultDoctrine(), false).toJson()
  doAssert installed["note"] == %(repeat("a", 139) & "🐜")
  doAssert installed["say"] == %(repeat("b", 31) & "🐜")
  doAssert installed["recall"] == %false

  var expected: seq[tuple[text, body: string, accepted: bool]]
  proc record(text: string, accepted = false, status = 200) =
    let turn = expected.len
    let decision = capture.beginDecision("case-" & $turn, "fixture",
      newJObject(), newJObject(), "before")
    decision.beginAttempt()
    let body = $(%*{"content": [{"type": "text", "text": text}]})
    decision.received(Response(code: status, body: body), 1)
    decision.replyText(text)
    capture.applied(decision, 0, installed, %*{"turn": turn, "seat": 0},
      "llm", "after")
    expected.add((text, body, accepted))

  record($raw, true)
  record("```json\n" & $raw & "\n```", true)
  record($raw, status = 503)
  record(($raw).replace("\"scouts\":40", "\"scouts\":40,\"scouts\":40"))
  record(($raw).replace("\"scouts\":40", "\"scouts\":040"))
  record(($raw).replace("\"scouts\":40", "\"scouts\":40.0"))
  record(($raw).replace("\"scouts\":40", "\"scouts\":\"40\""))
  record(($raw).replace("🐜 more", "🐜\\uDC00"))
  record(($raw)[0 .. ^2])
  record("prefix " & $raw)
  record($raw & " {}")
  record(($raw).replace("[2,3]", "[56,16]"))
  record(($raw).replace("\"poach\":0,", ""))
  record(($raw).replace("\"lay_home\":30", "\"lay_home\":31"))
  record(($raw).replace("\"poach\":0", "\"poach\":0,\"extra\":0"))
  var wrongType = copy(raw)
  wrongType["note"] = %140
  record($wrongType)
  wrongType = copy(raw)
  wrongType["say"] = newJNull()
  record($wrongType)
  raw["note"] = %"different"
  record($raw)
  raw = copy(installed)
  raw["say"] = %"different"
  record($raw)
  raw = copy(installed)
  raw["recall"] = %true
  record($raw)

  capture.finishCapture(%*{"reason": "complete", "scores": [0, 0, 0, 0]})
  var seen = 0
  for line in lines(path):
    let row = parseJson(line)
    if row["event_type"].getStr() != "decision": continue
    let (text, body, accepted) = expected[seen]
    let attempt = row["attempts"][0]
    doAssert attempt["response"] == %text
    doAssert decode(attempt["response_body_b64"].getStr()) == body
    doAssert attempt["accepted"] == %accepted, "unexpected credit for case " & $seen
    doAssert row["executed_action"] == installed
    if accepted:
      doAssert row["selected_attempt_id"] == attempt["attempt_id"]
      doAssert row["action_status"].getStr() == "accepted"
    else:
      doAssert row["selected_attempt_id"].kind == JNull
      doAssert row["action_status"].getStr() == "rejected"
    inc seen
  doAssert seen == expected.len
  echo "passed ", seen, " doctrine capture cases"

run()
