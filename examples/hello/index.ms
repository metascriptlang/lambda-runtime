import { startLambda, LambdaContext, LambdaError, getTimeRemaining } from "../../index";

function handler(event: string, ctx: LambdaContext): Result<string, LambdaError> {
	const remaining = getTimeRemaining(ctx);
	return Result.ok("Hello from MetaScript Lambda! requestId=" + ctx.awsRequestId + " remaining=" + remaining.toString() + "ms");
}

startLambda(handler);
