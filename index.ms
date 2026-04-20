/**
 * @metascript/lambda-runtime — AWS Lambda Custom Runtime for MetaScript.
 *
 *   import { startLambda, LambdaContext, LambdaError } from "@metascript/lambda-runtime";
 *
 *   function handler(event: string, ctx: LambdaContext): Result<string, LambdaError> {
 *       return Result.ok("Hello from MetaScript!");
 *   }
 *
 *   startLambda(handler);
 *
 * Spec: https://docs.aws.amazon.com/lambda/latest/dg/runtimes-api.html
 */

export { LambdaContext, LambdaError, LambdaHandler, LambdaConfig, getTimeRemaining } from "./types";
export { readConfig } from "./environment";
export { startLambda } from "./runtime";
