import {
	INodeType,
	INodeTypeDescription,
	ISupplyDataFunctions,
	SupplyData,
} from 'n8n-workflow';
import { ChatOpenAI, type ClientOptions } from '@langchain/openai';
import {
	createHttpsAgent,
	buildCustomHeaders,
	type IToadstarApiCredentials,
} from '../utils/sslHelper';

export class ToadstarLanguageModel implements INodeType {
	description: INodeTypeDescription = {
		displayName: 'TOADSTAR Language Model',
		name: 'toadstarLanguageModel',
		icon: 'file:toadstar.svg',
		group: ['transform'],
		version: 1,
		description: 'OpenAI-compatible Language Model for agents — with mTLS authentication and custom headers',
		defaults: {
			name: 'TOADSTAR Language Model',
		},
		codex: {
			categories: ['AI'],
			subcategories: {
				AI: ['Language Models', 'Root Nodes'],
			},
			resources: {
				primaryDocumentation: [
					{
						url: 'https://github.com/your-org/n8n-nodes-toadstar',
					},
				],
			},
		},
		// eslint-disable-next-line n8n-nodes-base/node-class-description-inputs-wrong-regular-node
		inputs: [],
		// eslint-disable-next-line n8n-nodes-base/node-class-description-outputs-wrong
		outputs: ['ai_languageModel' as const],
		outputNames: ['Model'],
		credentials: [
			{
				name: 'toadstarApi',
				required: true,
			},
		],
		properties: [
			{
				displayName: 'Model',
				name: 'model',
				type: 'string',
				default: 'qwen2.5:0.5b',
				description: 'The model to use for the language model',
			},
			{
				displayName: 'Options',
				name: 'options',
				type: 'collection',
				placeholder: 'Add Option',
				default: {},
				options: [
					{
						displayName: 'Temperature',
						name: 'temperature',
						type: 'number',
						typeOptions: {
							minValue: 0,
							maxValue: 2,
							numberStepSize: 0.1,
						},
						default: 0.7,
						description: 'Sampling temperature (0 = deterministic, 2 = most random)',
					},
					{
						displayName: 'Max Tokens',
						name: 'maxTokens',
						type: 'number',
						typeOptions: {
							minValue: -1,
						},
						default: -1,
						description: 'Maximum number of tokens to generate (-1 for model default)',
					},
					{
						displayName: 'Top P',
						name: 'topP',
						type: 'number',
						typeOptions: {
							minValue: 0,
							maxValue: 1,
							numberStepSize: 0.1,
						},
						default: 1,
						description: 'Nucleus sampling parameter',
					},
					{
						displayName: 'Frequency Penalty',
						name: 'frequencyPenalty',
						type: 'number',
						typeOptions: {
							minValue: -2,
							maxValue: 2,
							numberStepSize: 0.1,
						},
						default: 0,
						description: 'Penalty for token frequency in the text so far',
					},
					{
						displayName: 'Presence Penalty',
						name: 'presencePenalty',
						type: 'number',
						typeOptions: {
							minValue: -2,
							maxValue: 2,
							numberStepSize: 0.1,
						},
						default: 0,
						description: 'Penalty for token presence in the text so far',
					},
					{
						displayName: 'Timeout',
						name: 'timeout',
						type: 'number',
						typeOptions: {
							minValue: 0,
						},
						default: 300000,
						description: 'Request timeout in milliseconds (default 5 minutes for CPU inference)',
					},
					{
						displayName: 'Custom Headers',
						name: 'customHeaders',
						type: 'fixedCollection',
						default: {},
						typeOptions: {
							multipleValues: true,
						},
						description: 'Custom HTTP headers to include with every request',
						options: [
							{
								name: 'values',
								displayName: 'Header',
								values: [
									{
										displayName: 'Name',
										name: 'name',
										type: 'string',
										default: '',
										description: 'Header name',
									},
									{
										displayName: 'Value',
										name: 'value',
										type: 'string',
										default: '',
										description: 'Header value',
									},
								],
							},
						],
					},
				],
			},
		],
	};

	async supplyData(this: ISupplyDataFunctions, itemIndex: number): Promise<SupplyData> {
		const credentials = await this.getCredentials<IToadstarApiCredentials>('toadstarApi');
		const model = this.getNodeParameter('model', itemIndex, 'qwen2.5:3b') as string;
		const options = this.getNodeParameter('options', itemIndex, {}) as {
			temperature?: number;
			maxTokens?: number;
			topP?: number;
			frequencyPenalty?: number;
			presencePenalty?: number;
			timeout?: number;
			customHeaders?: { values?: Array<{ name: string; value: string }> };
		};

		// Build HTTPS agent for mTLS from credential SSL fields
		const httpsAgent = createHttpsAgent(credentials);

		// Build custom headers from node options
		const customHeaders = buildCustomHeaders(options.customHeaders);

		// Configure client options
		const clientOptions: ClientOptions = {};
		if (httpsAgent) {
			clientOptions.httpAgent = httpsAgent;
		}
		if (Object.keys(customHeaders).length > 0) {
			clientOptions.defaultHeaders = customHeaders;
		}

		// Build ChatOpenAI configuration (used for language model)
		const modelConfig: ConstructorParameters<typeof ChatOpenAI>[0] = {
			modelName: model,
			openAIApiKey: 'ollama',
			configuration: {
				baseURL: credentials.baseUrl,
				...clientOptions,
			},
		};

		if (options.temperature !== undefined) {
			modelConfig.temperature = options.temperature;
		}
		if (options.maxTokens !== undefined && options.maxTokens !== -1) {
			modelConfig.maxTokens = options.maxTokens;
		}
		if (options.topP !== undefined) {
			modelConfig.topP = options.topP;
		}
		if (options.frequencyPenalty !== undefined) {
			modelConfig.frequencyPenalty = options.frequencyPenalty;
		}
		if (options.presencePenalty !== undefined) {
			modelConfig.presencePenalty = options.presencePenalty;
		}
		if (options.timeout !== undefined) {
			modelConfig.timeout = options.timeout;
		}

		const languageModel = new ChatOpenAI(modelConfig);

		return {
			response: languageModel,
		};
	}
}
