#!/bin/bash
EW_BIN="$HOME/.cache/emulator-wtf/ew-cli"
# orb version, bumped on every release
ORB_VERSION="0.3.5"

# args holds the actual ew-cli invocation, printable_args the same with secrets masked
args=("$EW_BIN")
printable_args=("$EW_BIN")

add_args() {
    args+=("$@")
    printable_args+=("$@")
}

add_secret_arg() {
    args+=("$1" "$2")
    printable_args+=("$1" "***")
}

fail() {
    echo "Error: $1" >&2
    exit 1
}

# CircleCI passes boolean parameters as 1/0, accept true/false too
is_true() {
    [[ "$1" == "1" || "$1" == "true" ]]
}

is_false() {
    [[ "$1" == "0" || "$1" == "false" ]]
}

# prints the non-empty lines of $1, with leading and trailing whitespace trimmed
trimmed_lines() {
    local line
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        if [[ -n "$line" ]]; then
            printf '%s\n' "$line"
        fi
    done <<< "$1"
}

# joins the non-empty, trimmed lines of $1 with the separator $2
join_lines() {
    local joined="" line
    while IFS= read -r line; do
        joined+="${joined:+$2}$line"
    done < <(trimmed_lines "$1")
    printf '%s' "$joined"
}

# expands ${VAR} references in $1 using the CircleCI CLI
expand_env_vars() {
    if [[ "$1" == *'$'* ]]; then
        circleci env subst "$1"
    else
        printf '%s' "$1"
    fi
}

# Authentication
# hand the token over via EW_API_TOKEN so that it never shows up in the arguments
if [[ -n "$API_TOKEN_VAR" && "$API_TOKEN_VAR" != "EW_API_TOKEN" ]]; then
    export EW_API_TOKEN="${!API_TOKEN_VAR}"
fi

if [[ -z "$EW_API_TOKEN" ]]; then
    fail "${API_TOKEN_VAR:-EW_API_TOKEN} environment variable is not set. Set it in your project settings or context, or use the configure_credentials command."
fi

# File options
if [[ -n "$LIBRARY_TEST_APK" ]]; then
    if [[ -n "$APP_APK" || -n "$TEST_APK" ]]; then
        fail "library_test can't be combined with app or test."
    fi
    add_args "--library-test" "$LIBRARY_TEST_APK"
else
    if [[ -z "$APP_APK" ]]; then
        fail "app must be specified (or use library_test for library projects)."
    fi
    if [[ -z "$TEST_APK" ]]; then
        fail "test must be specified (or use library_test for library projects)."
    fi
    add_args "--app" "$APP_APK" "--test" "$TEST_APK"
fi

if [[ -n "$ADDITIONAL_APKS" ]]; then
    add_args "--additional-apks" "$(join_lines "$ADDITIONAL_APKS" ",")"
fi

if is_false "$FILE_CACHE"; then
    add_args "--no-file-cache"
fi

if [[ -n "$FILE_CACHE_TTL" ]]; then
    add_args "--file-cache-ttl" "$FILE_CACHE_TTL"
fi

# Test configuration
if [[ -n "$DISPLAY_NAME" ]]; then
    add_args "--display-name" "$DISPLAY_NAME"
fi

if [[ -n "$DEVICES" ]]; then
    # shellcheck disable=SC2086
    for device in $(echo $DEVICES | xargs); do
        add_args "--device" "$device"
    done
fi

if [[ -n "$TEST_RUNNER_CLASS" ]]; then
    add_args "--test-runner-class" "$TEST_RUNNER_CLASS"
fi

if is_true "$USE_ORCHESTRATOR"; then
    add_args "--use-orchestrator"
fi

if is_true "$CLEAR_PACKAGE_DATA"; then
    add_args "--clear-package-data"
fi

if [[ -n "$NUM_FLAKY_TEST_ATTEMPTS" && "$NUM_FLAKY_TEST_ATTEMPTS" != "0" ]]; then
    add_args "--num-flaky-test-attempts" "$NUM_FLAKY_TEST_ATTEMPTS"
fi

if [[ -n "$FLAKY_TEST_REPEAT_MODE" ]]; then
    add_args "--flaky-test-repeat-mode" "$FLAKY_TEST_REPEAT_MODE"
fi

if [[ -n "$TIMEOUT" ]]; then
    add_args "--timeout" "$TIMEOUT"
fi

if [[ -n "$TEST_TARGETS" ]]; then
    add_args "--test-targets" "$(join_lines "$TEST_TARGETS" ";")"
fi

if [[ -n "$ENVIRONMENT_VARIABLES" ]]; then
    add_args "--environment-variables" "$(join_lines "$ENVIRONMENT_VARIABLES" ",")"
fi

if [[ -n "$SECRET_ENVIRONMENT_VARIABLES" ]]; then
    secret_env_vars=$(expand_env_vars "$(join_lines "$SECRET_ENVIRONMENT_VARIABLES" ",")") || fail "could not expand secret_environment_variables."
    add_secret_arg "--secret-environment-variables" "$secret_env_vars"
fi

if is_false "$TEST_CACHE"; then
    add_args "--no-test-cache"
fi

if is_true "$SIDE_EFFECTS"; then
    add_args "--side-effects"
fi

# Test sharding
if [[ -n "$NUM_UNIFORM_SHARDS" && "$NUM_UNIFORM_SHARDS" != "0" ]]; then
    add_args "--num-uniform-shards" "$NUM_UNIFORM_SHARDS"
fi

if [[ -n "$SHARD_TARGET_RUNTIME" && "$SHARD_TARGET_RUNTIME" != "0s" ]]; then
    add_args "--shard-target-runtime" "$SHARD_TARGET_RUNTIME"
fi

if [[ -n "$TESTCASE_DURATION_HINT" && "$TESTCASE_DURATION_HINT" != "0s" ]]; then
    add_args "--testcase-duration-hint" "$TESTCASE_DURATION_HINT"
fi

if [[ -n "$SHARD_UNIT" ]]; then
    add_args "--shard-unit" "$SHARD_UNIT"
fi

if [[ -n "$NUM_BALANCED_SHARDS" && "$NUM_BALANCED_SHARDS" != "0" ]]; then
    add_args "--num-balanced-shards" "$NUM_BALANCED_SHARDS"
fi

if [[ -n "$NUM_SHARDS" && "$NUM_SHARDS" != "0" ]]; then
    add_args "--num-shards" "$NUM_SHARDS"
fi

# Test outputs
if is_false "$RECORD_VIDEO"; then
    add_args "--no-record-video"
fi

if is_true "$WITH_COVERAGE"; then
    add_args "--with-coverage"
fi

if [[ -n "$DIRECTORIES_TO_PULL" ]]; then
    add_args "--directories-to-pull" "$(join_lines "$DIRECTORIES_TO_PULL" ",")"
fi

if [[ -n "$OUTPUTS" ]]; then
    add_args "--outputs" "$(join_lines "$OUTPUTS" ",")"
fi

if [[ -n "$OUTPUTS_DIR" ]]; then
    add_args "--outputs-dir" "$OUTPUTS_DIR"
fi

# Network options (emulator)
if [[ -n "$DNS_SERVERS" ]]; then
    while IFS= read -r dns_server; do
        add_args "--dns-server" "$dns_server"
    done < <(trimmed_lines "$DNS_SERVERS")
fi

if [[ -n "$DNS_OVERRIDES" ]]; then
    while IFS= read -r dns_override; do
        add_args "--dns-override" "$dns_override"
    done < <(trimmed_lines "$DNS_OVERRIDES")
fi

if is_true "$EGRESS_TUNNEL"; then
    add_args "--egress-tunnel"
fi

if [[ -n "$EGRESS_LOCALHOST_FWD_IP" ]]; then
    add_args "--egress-localhost-fwd-ip" "$EGRESS_LOCALHOST_FWD_IP"
fi

# Network options (ew-cli)
if [[ -n "$PROXY_HOST" ]]; then
    add_args "--proxy-host" "$PROXY_HOST"
fi

if [[ -n "$PROXY_PORT" ]]; then
    add_args "--proxy-port" "$PROXY_PORT"
fi

if [[ -n "$PROXY_USER" ]]; then
    add_args "--proxy-user" "$PROXY_USER"
fi

if [[ -n "$PROXY_PASSWORD_VAR" && -n "${!PROXY_PASSWORD_VAR}" ]]; then
    add_secret_arg "--proxy-password" "${!PROXY_PASSWORD_VAR}"
fi

# Operation
if is_true "$ASYNC"; then
    add_args "--async"
fi

add_args "--ew-integration" "circleci-orb $ORB_VERSION"

echo "${printable_args[@]}"

# execute
"${args[@]}"
