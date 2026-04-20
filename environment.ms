/**
 * Read AWS_LAMBDA_* environment variables once at cold start.
 */

import { env } from "std/process";
import { LambdaConfig } from "./types";

export function readConfig(): LambdaConfig {
	const memStr = env.get("AWS_LAMBDA_FUNCTION_MEMORY_SIZE");
	let memMb: int32 = 128;
	if (memStr.length > 0) {
		memMb = memStr.parseInt() as int32;
	}
	return {
		runtimeApi: env.get("AWS_LAMBDA_RUNTIME_API"),
		functionName: env.get("AWS_LAMBDA_FUNCTION_NAME"),
		functionVersion: env.get("AWS_LAMBDA_FUNCTION_VERSION"),
		memoryLimitInMb: memMb,
		logGroupName: env.get("AWS_LAMBDA_LOG_GROUP_NAME"),
		logStreamName: env.get("AWS_LAMBDA_LOG_STREAM_NAME"),
	};
}
