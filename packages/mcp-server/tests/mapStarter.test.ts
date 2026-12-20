import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { expect, it, vi } from "vitest";
import type { StudioBridge } from "../src/protocol.js";
import { loadConfig } from "../src/security/config.js";
import { registerBridgeTools } from "../src/tools/registry.js";

it("returns a starter as an editable dry run and never queues a placement", async () => {
  const server = new McpServer({ name: "test-server", version: "1" });
  const client = new Client({ name: "test-client", version: "1" });
  const sendCommand = vi.fn().mockResolvedValue({
    mapName: "Arena", style: "lowpoly", instances: [{ className: "SpawnLocation", name: "NorthSpawn" }]
  });
  const config = loadConfig({ ROBLOX_STUDIO_BRIDGE_MAX_OBJECT_COUNT: "2" });
  registerBridgeTools(server, { sendCommand } as unknown as StudioBridge, config);
  const [clientTransport, serverTransport] = InMemoryTransport.createLinkedPair();
  await server.connect(serverTransport);
  await client.connect(clientTransport);
  try {
    const name = "map_get_starter";
    const response = await client.callTool({ name, arguments: { template: "Arena" } });
    expect(sendCommand).toHaveBeenCalledWith(name, { template: "Arena", origin: [0, 0, -64], rotation: 0 });
    const text = response.content.find(item => item.type === "text");
    expect(text && JSON.parse(text.text)).toMatchObject({
      dryRun: true,
      sceneSpec: { mapName: "Arena", rootPath: "Workspace/MapDrafts", instances: [{ name: "NorthSpawn" }] },
      plan: { allowedToApply: false, objectCount: 3 }
    });
    for (const invalid of [{ template: "Unknown" }, { rotation: 45 }, { origin: [0, 0, 10001] }]) {
      const bad = await client.callTool({ name, arguments: { template: "Arena", ...invalid } });
      expect(bad.isError).toBe(true);
    }
    expect(sendCommand).toHaveBeenCalledTimes(1);
  } finally {
    await client.close();
    await server.close();
  }
});
