import {
	ICredentialType,
	INodeProperties,
} from 'n8n-workflow';

export class ToadstarApi implements ICredentialType {
	name = 'toadstarApi';
	displayName = 'TOADSTAR API';
	documentationUrl = 'https://github.com/your-org/n8n-nodes-toadstar';

	properties: INodeProperties[] = [
		{
			displayName: 'Base URL',
			name: 'baseUrl',
			type: 'string',
			default: 'https://ollama-proxy:8443/v1',
			placeholder: 'https://your-server:8443/v1',
			description: 'Base URL of the OpenAI-compatible API endpoint',
			required: true,
		},
		// ── mTLS / SSL Certificate Fields ──
		// All sensitive fields use password:true for UI masking.
		// Credentials are always encrypted at rest by n8n.
		{
			displayName: 'CA Certificate',
			name: 'caCertificate',
			type: 'string',
			typeOptions: {
				password: true,
				rows: 5,
			},
			default: '',
			description: 'PEM-encoded CA certificate for server verification (paste full contents of ca.crt)',
		},
		{
			displayName: 'Client Certificate',
			name: 'clientCertificate',
			type: 'string',
			typeOptions: {
				password: true,
				rows: 5,
			},
			default: '',
			description: 'PEM-encoded client certificate for mTLS authentication (paste full contents of client.crt)',
		},
		{
			displayName: 'Client Key',
			name: 'clientKey',
			type: 'string',
			typeOptions: {
				password: true,
				rows: 5,
			},
			default: '',
			description: 'PEM-encoded client private key for mTLS authentication (paste full contents of client.key)',
		},
		{
			displayName: 'Passphrase',
			name: 'passphrase',
			type: 'string',
			typeOptions: {
				password: true,
			},
			default: '',
			description: 'Passphrase for the client private key (if encrypted)',
		},
	];
}
