## Hosted calls must reach the native sidecar without provider credentials.
include "../src/hive/llm"

block:
  putEnv("COWORLD_LLM_ENDPOINT", "http://127.0.0.1:9100/")
  putEnv("COWORLD_LLM_MODEL", "anthropic/claude-sonnet-4.6")
  putEnv("AWS_ENDPOINT_URL_BEDROCK_RUNTIME", "http://retired.invalid")
  putEnv("ANTHROPIC_API_KEY", "local-key-must-not-be-used")
  let client = newLlmClient()
  for slot in 0 .. 1:
    let request = client.requestFor("rules", "private view", slot)
    doAssert request.url == "http://127.0.0.1:9100/v1/messages"
    doAssert request.headers["X-Coworld-Player-Slot"] == $slot
    let body = parseJson(request.body)
    doAssert body["model"].getStr() == "anthropic/claude-sonnet-4.6"
    doAssert not body.hasKey("anthropic_version")
    doAssert not body.hasKey("output_config")
    ## The sidecar requires every parameter to be supported by the routed
    ## model; Haiku 5.5 accepts no sampling knobs and must not reason.
    doAssert not body.hasKey("temperature")
    doAssert not body.hasKey("top_p")
    doAssert not body.hasKey("thinking")
  echo "hosted sidecar routing and seat attribution passed"

block:
  delEnv("COWORLD_LLM_MODEL")
  let client = newLlmClient()
  doAssert client.model == "anthropic/claude-haiku-5.5"
  let body = parseJson(client.requestFor("rules", "private view", 0).body)
  doAssert body["model"].getStr() == "anthropic/claude-haiku-5.5"
  doAssert not body.hasKey("temperature")
  echo "hosted sidecar default model passed"
