import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { expect, it, vi } from "vitest";
import type { StudioBridge } from "../src/protocol.js";
import { loadConfig } from "../src/security/config.js";
import { registerBridgeTools } from "../src/tools/registry.js";

it("keeps patch inputs bounded and forwards only declared fields and property values", async () => {
  const server = new McpServer({ name: "test-server", version: "1" });
  const client = new Client({ name: "test-client", version: "1" });
  const sendCommand = vi.fn().mockResolvedValue({ ok: true });
  registerBridgeTools(server, { sendCommand } as unknown as StudioBridge, loadConfig({}));
  const [clientTransport, serverTransport] = InMemoryTransport.createLinkedPair();
  await server.connect(serverTransport);
  await client.connect(clientTransport);
  try {
    const name = "studio_patch_instances";
    const { tools } = await client.listTools();
    expect(tools.find(tool => tool.name === name)?.inputSchema).toMatchObject({
      additionalProperties: false,
      properties: { operations: { maxItems: 500, items: { additionalProperties: false } } }
    });

    const operation = {
      instancePath: "Workspace/MapDrafts/Pier/Deck",
      properties: { Size: { type: "Vector3", value: [6, 1, 8] } }
    };
    const oversized = await client.callTool({ name, arguments: { operations: Array(501).fill(operation) } });
    expect(oversized.isError).toBe(true);
    expect(sendCommand).not.toHaveBeenCalled();

    const result = await client.callTool({
      name, arguments: { extra: true, operations: [{ ...operation, extra: true }] }
    });
    expect(result.isError).not.toBe(true);
    expect(sendCommand.mock.calls[0][1]).toEqual({ operations: [{ action: "set", ...operation }] });
  } finally {
    await client.close();
    await server.close();
  }
});
