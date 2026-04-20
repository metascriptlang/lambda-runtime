/**
 * Lambda Runtime Types.
 * Shapes match the AWS Lambda Runtime API wire contract:
 *   https://docs.aws.amazon.com/lambda/latest/dg/runtimes-api.html
 */

/**
 * Per-invocation context populated from AWS Lambda Runtime API response
 * headers on GET /invocation/next and env vars read at cold start.
 */
export interface LambdaContext {
	awsRequestId: string;
	invokedFunctionArn: string;
	deadlineMs: int64;           // Unix-epoch ms; Lambda kills the invocation at this time
	traceId: string;             // Lambda-Runtime-Trace-Id header (X-Ray)
	clientContext: string;       // AWS Mobile SDK invocations
	identity: string;            // AWS Mobile SDK invocations
	functionName: string;
	functionVersion: string;
	memoryLimitInMb: int32;
	logGroupName: string;
	logStreamName: string;
}

/**
 * Handler failure value. Serialized to /invocation/{id}/error as:
 *   {"errorMessage":"...","errorType":"...","stackTrace":[]}
 *
 * `errorType` is a freeform user-chosen label — AWS accepts any string.
 */
export interface LambdaError {
	errorType: string;
	errorMessage: string;
}

/**
 * User handler. Receives the raw event JSON plus context, returns a
 * Result:
 *   Result.ok(body)          → POST /invocation/{id}/response
 *   Result.err(LambdaError)  → POST /invocation/{id}/error
 */
export type LambdaHandler = (
	event: string,
	ctx: LambdaContext,
) => Result<string, LambdaError>;

/**
 * Internal — runtime configuration loaded from AWS_LAMBDA_* env vars at
 * cold start, threaded through the invocation loop so per-invocation
 * code doesn't re-read the environment.
 */
export interface LambdaConfig {
	runtimeApi: string;
	functionName: string;
	functionVersion: string;
	memoryLimitInMb: int32;
	logGroupName: string;
	logStreamName: string;
}

/**
 * Milliseconds remaining until Lambda's invocation deadline.
 * Negative return means the deadline has passed (Lambda will have already
 * started tearing down the invocation — treat as hard timeout).
 *
 * Mirrors AWS SDK's `context.getRemainingTimeInMillis()`.
 */
export function getTimeRemaining(ctx: LambdaContext): int64 {
	const now = Date.now() as int64;
	return ctx.deadlineMs - now;
}

// ===== Tests =====

function makeCtx(deadlineMs: int64): LambdaContext {
	return {
		awsRequestId: "",
		invokedFunctionArn: "",
		deadlineMs: deadlineMs,
		traceId: "",
		clientContext: "",
		identity: "",
		functionName: "",
		functionVersion: "",
		memoryLimitInMb: 128,
		logGroupName: "",
		logStreamName: "",
	};
}

test "getTimeRemaining positive when deadline is future" {
	const ctx = makeCtx((Date.now() as int64) + (10000 as int64));
	const r = getTimeRemaining(ctx);
	assert r > (0 as int64);
	assert r <= (10000 as int64);
}

test "getTimeRemaining negative when deadline has passed" {
	const ctx = makeCtx((Date.now() as int64) - (5000 as int64));
	assert getTimeRemaining(ctx) < (0 as int64);
}

test "getTimeRemaining equals deadline minus now" {
	const fixedDeadline = (Date.now() as int64) + (1234 as int64);
	const ctx = makeCtx(fixedDeadline);
	// Allow 100ms of clock drift between makeCtx and this call.
	const r = getTimeRemaining(ctx);
	assert r >= (1100 as int64);
	assert r <= (1234 as int64);
}
