// Event parsers for AWS Lambda triggers. Import specific event types by
// name — tree-shakable, dead parsers stay out of the binary.
//
// Currently supported: API Gateway v2 / Function URL.
// Planned: SQS, S3, EventBridge.

export {
	ApiGwV2Event, ApiGwV2Response,
	parseApiGwV2, serializeApiGwV2Response,
} from "./apigw-v2";
