/**
 * AWS Lambda Custom Runtime — invocation loop.
 *
 * Spec:      https://docs.aws.amazon.com/lambda/latest/dg/runtimes-api.html
 * Reference: awslabs/aws-lambda-cpp
 *
 *   GET  /2018-06-01/runtime/invocation/next           → blocks until event
 *   POST /2018-06-01/runtime/invocation/{id}/response  → handler success
 *   POST /2018-06-01/runtime/invocation/{id}/error     → handler failure
 */

import { request } from "std/http/client";
import { HttpMethod, HttpHeaders, RequestOptions } from "std/http/types";
import { createHeaders, setHeader, getHeader } from "std/http/headers";
import { env } from "std/process";
import { jsonString, jsonArray, jsonObject } from "std/core/json/builder";
import { JsonValue } from "std/core/json/types";
import { stringify } from "std/core/json/stringify";

import { LambdaContext, LambdaHandler, LambdaConfig, LambdaError } from "./types";
import { readConfig } from "./environment";

const API_PATH = "/2018-06-01/runtime";
const USER_AGENT = "@metascript/lambda-runtime/0.0.1";

// =============================================================================
// INTERNAL HELPERS
// =============================================================================

interface HostPort {
	host: string;
	port: int32;
}

// Parse "127.0.0.1:9001" → { host, port }. Lambda sets AWS_LAMBDA_RUNTIME_API
// in that shape. Fallback port 80 if a colon isn't present.
function parseHostPort(s: string): HostPort {
	const i = s.indexOf(":");
	if (i < 0) return { host: s, port: 80 };
	const portStr = s.slice(i + 1, s.length);
	return {
		host: s.slice(0, i),
		port: portStr.parseInt() as int32,
	};
}

function parseI64(s: string): int64 {
	if (s.length === 0) return 0;
	return s.parseInt();
}

function extractContext(headers: HttpHeaders, config: LambdaConfig): LambdaContext {
	return {
		awsRequestId: getHeader(headers, "lambda-runtime-aws-request-id"),
		invokedFunctionArn: getHeader(headers, "lambda-runtime-invoked-function-arn"),
		deadlineMs: parseI64(getHeader(headers, "lambda-runtime-deadline-ms")),
		traceId: getHeader(headers, "lambda-runtime-trace-id"),
		clientContext: getHeader(headers, "lambda-runtime-client-context"),
		identity: getHeader(headers, "lambda-runtime-cognito-identity"),
		functionName: config.functionName,
		functionVersion: config.functionVersion,
		memoryLimitInMb: config.memoryLimitInMb,
		logGroupName: config.logGroupName,
		logStreamName: config.logStreamName,
	};
}

// AWS /error wire format:
//   {"errorMessage":"...","errorType":"...","stackTrace":[]}
function formatErrorPayload(err: LambdaError): string {
	const emptyStack: JsonValue[] = [];
	const keys: string[] = ["errorMessage", "errorType", "stackTrace"];
	const values: JsonValue[] = [
		jsonString(err.errorMessage),
		jsonString(err.errorType),
		jsonArray(emptyStack),
	];
	return stringify(jsonObject(keys, values), false);
}

// Build a RequestOptions against the runtime API.
//   timeout = 0 → no socket timeout; use this for /next which may block
//   for minutes while the Lambda container is idle.
function runtimeReq(
	hp: HostPort,
	method: HttpMethod,
	path: string,
	body: string,
	timeoutMs: int32,
): RequestOptions {
	const h = createHeaders();
	setHeader(h, "user-agent", USER_AGENT);
	if (body.length > 0) {
		setHeader(h, "content-type", "application/json");
	}
	return {
		method: method,
		hostname: hp.host,
		port: hp.port,
		path: API_PATH + path,
		headers: h,
		body: body,
		timeout: timeoutMs,
		tls: false,
	};
}

// =============================================================================
// PUBLIC API
// =============================================================================

/**
 * Start the AWS Lambda Custom Runtime invocation loop. Blocks while polling
 * /next, dispatching to the handler, and POSTing the result.
 *
 * Retry policy (aws-lambda-cpp parity): 3 consecutive transport failures
 * cause the loop to exit and the process to terminate. Lambda recycles the
 * container on exit. A successful full invocation cycle resets the counter.
 *
 * Handler-level errors are NOT counted as transport failures — a handler
 * returning `Result.err` is posted to /error and the loop continues.
 */
export function startLambda(handler: LambdaHandler): void {
	const config = readConfig();
	const hp = parseHostPort(config.runtimeApi);
	const MAX_CONSECUTIVE_FAILURES: int32 = 3;
	let failures: int32 = 0;

	while (failures < MAX_CONSECUTIVE_FAILURES) {
		// 1. GET /invocation/next  (blocks until event)
		const nextRes = request(runtimeReq(hp, HttpMethod.GET, "/invocation/next", "", 0));
		if (!nextRes.ok) {
			failures = failures + 1;
			console.log(`lambda-runtime: GET /next failed (${failures}/${MAX_CONSECUTIVE_FAILURES}): ${nextRes.error.message}`);
			continue;
		}
		const resp = nextRes.value;
		if (resp.status !== 200) {
			failures = failures + 1;
			console.log(`lambda-runtime: GET /next HTTP ${resp.status.toString()} (${failures}/${MAX_CONSECUTIVE_FAILURES})`);
			continue;
		}

		// 2. Extract context.
		const ctx = extractContext(resp.headers, config);

		// 3. Propagate X-Ray trace so AWS SDK child calls inherit it.
		if (ctx.traceId.length > 0) {
			env.set("_X_AMZN_TRACE_ID", ctx.traceId);
		}

		// 4. Dispatch to handler.
		const result = handler(resp.body, ctx);

		// 5. POST result — /response on Ok, /error on Err.
		let postPath: string;
		let postBody: string;
		if (result.ok) {
			postPath = "/invocation/" + ctx.awsRequestId + "/response";
			postBody = result.value;
		} else {
			postPath = "/invocation/" + ctx.awsRequestId + "/error";
			postBody = formatErrorPayload(result.error);
		}
		const postRes = request(runtimeReq(hp, HttpMethod.POST, postPath, postBody, 30000));
		if (!postRes.ok) {
			failures = failures + 1;
			console.log(`lambda-runtime: POST ${postPath} failed (${failures}/${MAX_CONSECUTIVE_FAILURES}): ${postRes.error.message}`);
			continue;
		}

		// Full cycle OK → reset counter.
		failures = 0;
	}

	console.log(`lambda-runtime: exiting after ${MAX_CONSECUTIVE_FAILURES} consecutive transport failures`);
}

// ===== Tests =====

test "parseHostPort extracts host and port" {
	const hp = parseHostPort("127.0.0.1:9001");
	assert hp.host === "127.0.0.1";
	assert hp.port === 9001;
}

test "parseHostPort defaults port to 80 when no colon" {
	const hp = parseHostPort("localhost");
	assert hp.host === "localhost";
	assert hp.port === 80;
}

test "parseHostPort handles hostname with port" {
	const hp = parseHostPort("api.example.com:443");
	assert hp.host === "api.example.com";
	assert hp.port === 443;
}

test "parseI64 returns 0 on empty string" {
	assert parseI64("") === (0 as int64);
}

test "parseI64 parses positive integer" {
	assert parseI64("123456") === (123456 as int64);
}

test "formatErrorPayload emits AWS /error JSON shape" {
	const out = formatErrorPayload({ errorType: "TestErr", errorMessage: "boom" });
	assert out.contains("\"errorMessage\":\"boom\"");
	assert out.contains("\"errorType\":\"TestErr\"");
	assert out.contains("\"stackTrace\":[]");
}

test "formatErrorPayload handles empty message and type" {
	const out = formatErrorPayload({ errorType: "", errorMessage: "" });
	assert out.contains("\"errorMessage\":\"\"");
	assert out.contains("\"errorType\":\"\"");
	assert out.contains("\"stackTrace\":[]");
}
