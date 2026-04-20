/// <reference path="./.sst/platform/config.d.ts" />

// SST v3 Ion deploy config — AWS Lambda (arm64 Graviton) + HTTP API.
// Build the bootstrap binary BEFORE `sst deploy`:
//
//   msc build index.ms --target=c --os=linux --cpu=arm64 --release --strip --output=bootstrap
//   chmod +x bootstrap
//   bun sst deploy --stage dev

export default $config({
  app(input) {
    return {
      name: "metascript-apigw-hello",
      removal: input?.stage === "production" ? "retain" : "remove",
      home: "aws",
      providers: {
        aws: { region: "us-east-1" },
      },
    };
  },
  async run() {
    // Lambda — packages ./bootstrap into the deployment zip.
    // provided.al2023 + arm64 = smallest cold start on Graviton.
    // `bundle` must point to a directory containing ONLY the bootstrap
    // binary (and any runtime assets). Using "." would zip node_modules/
    // + .sst/ and blow past Lambda's 250 MB unzipped limit.
    const fn = new sst.aws.Function("Hello", {
      runtime: "provided.al2023",
      architecture: "arm64",
      handler: "bootstrap",
      bundle: "./build",
      memory: "128 MB",
      timeout: "10 seconds",
    });

    // HTTP API — routes every path to the handler.
    const api = new sst.aws.ApiGatewayV2("Api");
    api.route("ANY /{proxy+}", fn.arn);

    return {
      url: api.url,
      functionArn: fn.arn,
    };
  },
});
