import 'package:dart_mcp/client.dart';
import 'package:flutter_driving_mcp_server/flutter_driving_mcp_server.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';

/// What a client that reads only tool descriptions, and drops the server
/// instructions, is told about change reports.
void main() {
  Future<({String instructions, String snapshot})> served({
    required bool reportChanges,
  }) async {
    final wire = StreamChannelController<String>();
    FlutterDrivingServer(wire.foreign, reportChanges: reportChanges);
    final client = MCPClient(Implementation(name: 'test', version: '0.0.0'));
    final server = client.connectServer(wire.local);
    addTearDown(server.shutdown);
    final init = await server.initialize(
      InitializeRequest(
        protocolVersion: ProtocolVersion.latestSupported,
        capabilities: client.capabilities,
        clientInfo: client.implementation,
      ),
    );
    server.notifyInitialized();
    final tools = (await server.listTools(ListToolsRequest())).tools;
    final snapshot = tools.singleWhere((t) => t.name == 'snapshot');
    return (
      instructions: init.instructions ?? '',
      snapshot: snapshot.description ?? '',
    );
  }

  test('the snapshot tool says the change report replaces a final '
      'snapshot', () async {
    final (:instructions, :snapshot) = await served(reportChanges: true);
    expect(snapshot, contains('no final snapshot is needed'));
    expect(snapshot, contains('instead of taking another snapshot'));
    expect(instructions, isNot(contains('no final snapshot')));
  });

  test(
    'without change reports the snapshot tool does not mention them',
    () async {
      final (:instructions, :snapshot) = await served(reportChanges: false);
      expect(snapshot, isNot(contains('changed')));
      expect(snapshot, contains('semantics tree'));
    },
  );
}
