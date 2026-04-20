// AWS API Gateway v2 (HTTP API / Function URL) event parser.
//
// Minimal subset of fields — covers ~80% of handler use cases. Additional
// fields (stageVariables, cookies, pathParameters, requestContext.http.*)
// can be added opportunistically when a real handler needs them.
//
// Spec:
//   https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-lambda.html

import { HttpHeaders, createHeaders, setHeader } from "std/http";
import { parseJson, JsonValue, JsonKind } from "std/core/json";
import { jsonObject, jsonString, jsonInt } from "std/core/json/builder";
import { stringify } from "std/core/json/stringify";

// ===== Public types =====

// Request — subset. Expand as needed.
export interface ApiGwV2Event {
	method: string;        // requestContext.http.method
	path: string;          // rawPath
	headers: HttpHeaders;
	body: string;          // empty string if no body
	isBase64Encoded: boolean;
	requestId: string;     // requestContext.requestId
}

// Response — subset. Expand as needed.
export interface ApiGwV2Response {
	statusCode: int32;
	headers: HttpHeaders;
	body: string;
}

// ===== Internal JSON helpers =====

function getField(obj: JsonValue, key: string): JsonValue {
	if (obj === null || obj.kind !== JsonKind.Object) return null as unknown as JsonValue;
	let i = 0;
	while (i < obj.keys.length) {
		if (obj.keys[i] === key) return obj.values[i];
		i = i + 1;
	}
	return null as unknown as JsonValue;
}

function getStr(obj: JsonValue, key: string): string {
	const v = getField(obj, key);
	if (v === null || v.kind !== JsonKind.String) return "";
	return v.strVal;
}

function getBool(obj: JsonValue, key: string): boolean {
	const v = getField(obj, key);
	if (v === null || v.kind !== JsonKind.Bool) return false;
	return v.boolVal;
}

// Flatten { name → stringValue } JSON object into HttpHeaders.
function flattenHeaders(obj: JsonValue): HttpHeaders {
	const h = createHeaders();
	if (obj === null || obj.kind !== JsonKind.Object) return h;
	let i = 0;
	while (i < obj.keys.length) {
		const v = obj.values[i];
		if (v !== null && v.kind === JsonKind.String) {
			setHeader(h, obj.keys[i], v.strVal);
		}
		i = i + 1;
	}
	return h;
}

// ===== Public API =====

// Parse an API Gateway v2 event JSON string into a typed struct.
// Err value is a short description of what failed (for LambdaError.errorMessage).
export function parseApiGwV2(eventJson: string): Result<ApiGwV2Event, string> {
	const parsed = parseJson(eventJson);
	if (!parsed.ok) return Result.err("invalid event JSON");
	const root = parsed.value;
	if (root === null || root.kind !== JsonKind.Object) {
		return Result.err("event root is not an object");
	}

	const rc = getField(root, "requestContext");
	const http = getField(rc, "http");

	return Result.ok({
		method: getStr(http, "method"),
		path: getStr(root, "rawPath"),
		headers: flattenHeaders(getField(root, "headers")),
		body: getStr(root, "body"),
		isBase64Encoded: getBool(root, "isBase64Encoded"),
		requestId: getStr(rc, "requestId"),
	});
}

// Serialize a response struct into the JSON string AWS expects on
// /invocation/{id}/response.
export function serializeApiGwV2Response(resp: ApiGwV2Response): string {
	const hdrKeys: string[] = [];
	const hdrValues: JsonValue[] = [];
	let i = 0;
	while (i < resp.headers._names.length) {
		hdrKeys.push(resp.headers._names[i]);
		hdrValues.push(jsonString(resp.headers._values[i]));
		i = i + 1;
	}
	const headersJson = jsonObject(hdrKeys, hdrValues);

	const rootKeys = ["statusCode", "headers", "body"];
	const rootValues: JsonValue[] = [
		jsonInt(resp.statusCode as int64),
		headersJson,
		jsonString(resp.body),
	];
	return stringify(jsonObject(rootKeys, rootValues), false);
}

// ===== Tests =====

// Minimal synthetic APIGw v2 event. Fields not used by parseApiGwV2 are
// omitted so tests stay small — adding fields here as the parser grows
// field coverage is the expected workflow.
const SAMPLE_EVENT: string = "{"
	+ "\"version\":\"2.0\","
	+ "\"rawPath\":\"/hello/world\","
	+ "\"headers\":{\"content-type\":\"application/json\",\"x-test\":\"abc\"},"
	+ "\"body\":\"hello body\","
	+ "\"isBase64Encoded\":false,"
	+ "\"requestContext\":{"
		+ "\"requestId\":\"req-123\","
		+ "\"http\":{\"method\":\"POST\",\"path\":\"/hello/world\"}"
	+ "}}";

test "parseApiGwV2 extracts method, path, body, requestId" {
	const r = parseApiGwV2(SAMPLE_EVENT);
	assert r.ok;
	const req = r.value;
	assert req.method === "POST";
	assert req.path === "/hello/world";
	assert req.body === "hello body";
	assert req.requestId === "req-123";
	assert req.isBase64Encoded === false;
}

test "parseApiGwV2 flattens headers into HttpHeaders (lowercase keys)" {
	const r = parseApiGwV2(SAMPLE_EVENT);
	assert r.ok;
	const req = r.value;
	// headers.ms normalises names to lowercase; both keys round-trip.
	assert getHeader(req.headers, "content-type") === "application/json";
	assert getHeader(req.headers, "x-test") === "abc";
}

test "parseApiGwV2 rejects malformed JSON" {
	const r = parseApiGwV2("not valid json {");
	assert !r.ok;
}

test "parseApiGwV2 rejects non-object root" {
	const r = parseApiGwV2("[1,2,3]");
	assert !r.ok;
}

test "parseApiGwV2 defaults missing fields to empty" {
	const r = parseApiGwV2("{}");
	assert r.ok;
	const req = r.value;
	assert req.method === "";
	assert req.path === "";
	assert req.body === "";
	assert req.requestId === "";
	assert req.isBase64Encoded === false;
}

test "serializeApiGwV2Response emits valid shape" {
	const headers = createHeaders();
	setHeader(headers, "content-type", "application/json");
	const resp: ApiGwV2Response = {
		statusCode: 201,
		headers: headers,
		body: "{\"ok\":true}",
	};
	const out = serializeApiGwV2Response(resp);
	// Assert substring presence — doesn't depend on key ordering.
	assert out.contains("\"statusCode\":201");
	assert out.contains("\"body\":\"{\\\"ok\\\":true}\"");
	assert out.contains("\"content-type\":\"application/json\"");
}

// `getHeader` is imported in tests to verify flattening — re-use the same
// std/http import so we don't reach around the public surface.
import { getHeader } from "std/http";
