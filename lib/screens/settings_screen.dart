import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/tcp_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _ipController = TextEditingController(text: '172.20.10.5'); // Default example IP
  final TextEditingController _portController = TextEditingController(text: '5000');
  final TextEditingController _messageController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final tcpProvider = Provider.of<TcpProvider>(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings & Connectivity'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Raspberry Pi Connection',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _ipController,
              decoration: const InputDecoration(
                labelText: 'IP Address',
                border: OutlineInputBorder(),
                hintText: 'e.g., 192.168.1.100',
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _portController,
              decoration: const InputDecoration(
                labelText: 'Port',
                border: OutlineInputBorder(),
                hintText: 'e.g., 5000',
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: tcpProvider.isConnected
                        ? null
                        : () {
                            final host = _ipController.text;
                            final port = int.tryParse(_portController.text);
                            if (host.isNotEmpty && port != null) {
                              tcpProvider.connect(host, port);
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Connect'),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: ElevatedButton(
                    onPressed: tcpProvider.isConnected
                        ? () => tcpProvider.disconnect()
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Disconnect'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Status: ${tcpProvider.status}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: tcpProvider.isConnected ? Colors.green : Colors.grey,
              ),
            ),
            const Divider(height: 40),
            const Text(
              'Communication Test',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    decoration: const InputDecoration(
                      labelText: 'Message',
                      hintText: 'Type a message...',
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: tcpProvider.isConnected
                      ? () {
                          if (_messageController.text.isNotEmpty) {
                            tcpProvider.sendMessage(_messageController.text);
                            _messageController.clear();
                          }
                        }
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              height: 200,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ListView.builder(
                itemCount: tcpProvider.messages.length,
                itemBuilder: (context, index) {
                  return Text(tcpProvider.messages[index]);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
