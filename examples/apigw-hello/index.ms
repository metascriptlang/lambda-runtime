// API Gateway v2 hello — minimal typed handler.
// Parses the incoming APIGw v2 event, echoes method + path back.

import { startLambda, LambdaContext, LambdaError } from "../../index";
import { parseApiGwV2, serializeApiGwV2Response, ApiGwV2Response } from "../../events";
import { createHeaders, setHeader } from "std/http";

function handler(event: string, ctx: LambdaContext): Result<string, LambdaError> {
	const reqR = parseApiGwV2(event);
	if (!reqR.ok) {
		return Result.err({ errorType: "BadEvent", errorMessage: reqR.error });
	}
	const req = reqR.value;

	const headers = createHeaders();
	setHeader(headers, "content-type", "application/json");

	const resp: ApiGwV2Response = {
		statusCode: 200,
		headers: headers,
		body: `{"method":"${req.method}","path":"${req.path}","requestId":"${req.requestId}"}`,
	};
	return Result.ok(serializeApiGwV2Response(resp));
}

startLambda(handler);
