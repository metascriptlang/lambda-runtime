import { BuildConfig } from "std/build";

const config: BuildConfig = {
entry: "./index",
	fmt: { useTabs: true },
	package: {
		name: "@metascript/lambda-runtime",
		version: "0.0.1",
		description: "AWS Lambda runtime for MetaScript",
		license: "MIT",
		files: ["./events/**/*.ms", "./*.ms"],
	},
};


export default config;
