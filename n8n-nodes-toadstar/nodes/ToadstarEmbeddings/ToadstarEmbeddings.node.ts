import {
	INodeType,
	INodeTypeDescription,
	ISupplyDataFunctions,
	SupplyData,
} from 'n8n-workflow';
import { OpenAIEmbeddings, type ClientOptions } from '@langchain/openai';
import {
	createHttpsAgent,
	buildCustomHeaders,
	type IToadstarApiCredentials,
} from '../utils/sslHelper';

export class ToadstarEmbeddings implements INodeType {
	description: INodeTypeDescription = {
		displayName: 'TOADSTAR Embeddings',
		name: 'toadstarEmbeddings',
		icon: 'file:toadstar.svg',
		group: ['transform'],
		version: 1,
		description: 'OpenAI-compatible Embeddings with mTLS authentication and custom headers',
		defaults: {
			name: 'TOADSTAR Embeddings',
		},
		codex: {
			categories: ['AI'],
			subcategories: {
				AI: ['Embeddings'],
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
		outputs: ['ai_embedding' as const],
		outputNames: ['Embeddings'],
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
				default: 'nomic-embed-text',
				description: 'The model to use for generating embeddings',
			},
			{
				displayName: 'Options',
				name: 'options',
				type: 'collection',
				placeholder: 'Add Option',
				default: {},
				options: [
					{
						displayName: 'Batch Size',
						name: 'batchSize',
						type: 'number',
						typeOptions: {
							minValue: 1,
						},
						default: 512,
						description: 'Maximum number of texts to embed in a single request',
					},
					{
						displayName: 'Strip New Lines',
						name: 'stripNewLines',
						type: 'boolean',
						default: true,
						description: 'Whether to strip newline characters from input text before embedding',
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
		const model = this.getNodeParameter('model', itemIndex, 'nomic-embed-text') as string;
		const options = this.getNodeParameter('options', itemIndex, {}) as {
			batchSize?: number;
			stripNewLines?: boolean;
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

		// Build OpenAIEmbeddings configuration
		const embeddingsConfig: ConstructorParameters<typeof OpenAIEmbeddings>[0] = {
			modelName: model,
			openAIApiKey: 'ollama',
			configuration: {
				baseURL: credentials.baseUrl,
				...clientOptions,
			},
		};

		if (options.batchSize !== undefined) {
			embeddingsConfig.batchSize = options.batchSize;
		}
		if (options.stripNewLines !== undefined) {
			embeddingsConfig.stripNewLines = options.stripNewLines;
		}
		if (options.timeout !== undefined) {
			embeddingsConfig.timeout = options.timeout;
		}

		const embeddings = new OpenAIEmbeddings(embeddingsConfig);

		return {
			response: embeddings,
		};
	}
}
