import { BedrockRuntimeClient, ConverseCommand, Tool, Message } from '@aws-sdk/client-bedrock-runtime';
import { dynamicRegistry } from '../../tools/dynamic/registry.js';
import { AgentProvider, InvokeOptions } from './AgentProvider.js';

export class BedrockProvider implements AgentProvider {
  private client?: BedrockRuntimeClient;
  private modelId: string;
  private region: string;
  private apiKey?: string;

  constructor(region: string = process.env.AWS_REGION || 'us-east-1') {
    this.region = region;
    this.apiKey = process.env.AWS_BEDROCK_API_KEY || process.env.BEDROCK_API_KEY;
    this.modelId = process.env.AWS_BEDROCK_MODEL || (this.apiKey ? 'amazon.nova-lite-v1:0' : 'anthropic.claude-3-5-sonnet-20241022-v2:0');

    if (!this.apiKey) {
      this.client = new BedrockRuntimeClient({ region });
    }
  }

  // Maps Phase 1 MCP Zod/JSON schemas to Bedrock's Converse API Tool Format
  private getBedrockTools(): Tool[] {
    return dynamicRegistry.getActiveTools().map((tool) => ({
      toolSpec: {
        name: tool.name,
        description: tool.description,
        inputSchema: {
          json: tool.inputSchema as any,
        },
      },
    }));
  }

  public async invoke(messages: Message[], options?: InvokeOptions): Promise<Message | undefined> {
    const systemMessages = messages.filter(m => (m.role as string) === 'system');
    const nonSystemMessages = messages.filter(m => (m.role as string) !== 'system');

    let systemConfig: any[] | undefined = undefined;
    const systemText = options?.systemInstruction || (systemMessages[0]?.content?.[0]?.text);
    if (systemText) {
      systemConfig = [{ text: systemText }];
    } else if (systemMessages.length > 0) {
      systemConfig = systemMessages.map(sm => ({
        text: typeof sm.content === 'string' ? sm.content : (sm.content?.[0]?.text || '')
      }));
    }

    // Direct HTTP invocation when an AWS Bedrock Bearer Token / API Key is configured
    if (this.apiKey) {
      const encodedModel = encodeURIComponent(this.modelId);
      const url = `https://bedrock-runtime.${this.region}.amazonaws.com/model/${encodedModel}/converse`;

      const payload: any = {
        system: systemConfig,
        messages: nonSystemMessages,
        inferenceConfig: {
          maxTokens: 4096,
          temperature: 0.4,
        },
      };

      if (!options?.forceSummary) {
        payload.toolConfig = {
          tools: this.getBedrockTools(),
        };
      }

      const response = await fetch(url, {
        method: 'POST',
        headers: {
          'Authorization': `Bearer ${this.apiKey}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(payload),
      });

      if (!response.ok) {
        const errorText = await response.text().catch(() => '');
        throw new Error(`AWS Bedrock invocation failed (${response.status} ${response.statusText}): ${errorText}`);
      }

      const data = await response.json();
      return data.output?.message;
    }

    // Standard AWS SDK client invocation (IAM Task Role on ECS Fargate)
    const command = new ConverseCommand({
      modelId: this.modelId,
      system: systemConfig,
      messages: nonSystemMessages,
      inferenceConfig: {
        maxTokens: 4096,
        temperature: 0.4, // Lower temperature for deterministic planning
      },
      toolConfig: options?.forceSummary ? undefined : {
        tools: this.getBedrockTools(),
      },
    });

    try {
      const response = await this.client!.send(command);
      return response.output?.message;
    } catch (error) {
      console.error('[BedrockProvider] Invocation Error:', error);
      throw error;
    }
  }
}
