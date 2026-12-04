import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

// ---------- Rust core (FFI) ----------
typedef _Str2 = Pointer<Utf8> Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _Str3 = Pointer<Utf8> Function(
    Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);
typedef _FreeN = Void Function(Pointer<Utf8>);
typedef _FreeD = void Function(Pointer<Utf8>);

DynamicLibrary _open() => DynamicLibrary.open('libfileshare_core.so');

String _nativeSend(String dir, String file) {
  final lib = _open();
  final f = lib.lookupFunction<_Str2, _Str2>('fs_send');
  final free = lib.lookupFunction<_FreeN, _FreeD>('fs_free');
  final a = dir.toNativeUtf8(), b = file.toNativeUtf8();
  final r = f(a, b);
  final s = r.toDartString();
  free(r);
  calloc.free(a);
  calloc.free(b);
  return s;
}

String _nativeReceive(String dir, String ticket, String out) {
  final lib = _open();
  final f = lib.lookupFunction<_Str3, _Str3>('fs_receive');
  final free = lib.lookupFunction<_FreeN, _FreeD>('fs_free');
  final a = dir.toNativeUtf8(),
      b = ticket.toNativeUtf8(),
      c = out.toNativeUtf8();
  final r = f(a, b, c);
  final s = r.toDartString();
  free(r);
  calloc.free(a);
  calloc.free(b);
  calloc.free(c);
  return s;
}

// ---------- Theme ----------
const bg = Color(0xFF070B16);
const ink = Color(0xFFE8ECF8);
const muted = Color(0xFF9AA6C4);
const cyan = Color(0xFF22D3EE);
const violet = Color(0xFFA78BFA);
const green = Color(0xFF34D399);

void main() => runApp(const FileShareApp());

class FileShareApp extends StatelessWidget {
  const FileShareApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'FileShare',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: bg,
          colorScheme: const ColorScheme.dark(primary: cyan),
        ),
        home: const HomeScreen(),
      );
}

class Backdrop extends StatelessWidget {
  final Widget child;
  const Backdrop({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.9, -1.0),
            radius: 1.2,
            colors: [Color(0x598B5CF6), bg],
          ),
        ),
        child: SafeArea(
            child: Padding(padding: const EdgeInsets.all(20), child: child)),
      );
}

class Glass extends StatelessWidget {
  final Widget child;
  const Glass({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0x3378C8FF)),
        ),
        child: child,
      );
}

class NeonButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool outlined;
  const NeonButton(this.label, {super.key, this.onTap, this.outlined = false});
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Opacity(
          opacity: onTap == null ? 0.5 : 1,
          child: Container(
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: outlined
                  ? null
                  : const LinearGradient(colors: [cyan, violet]),
              borderRadius: BorderRadius.circular(16),
              border: outlined ? Border.all(color: cyan, width: 1.5) : null,
              boxShadow: outlined
                  ? null
                  : const [BoxShadow(color: Color(0x7322D3EE), blurRadius: 24)],
            ),
            child: Text(label,
                style: TextStyle(
                    color: outlined ? cyan : const Color(0xFF050816),
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    fontSize: 16)),
          ),
        ),
      );
}

// ---------- Screens ----------
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Backdrop(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('FILESHARE',
                style: TextStyle(
                    fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 2)),
            const SizedBox(height: 4),
            const Text('Fast. Encrypted. Peer to peer.',
                style: TextStyle(color: muted)),
            const SizedBox(height: 24),
            Row(children: [
              Expanded(
                  child: NeonButton('SEND',
                      onTap: () => Navigator.push(context,
                          MaterialPageRoute(builder: (_) => const SendScreen())))),
              const SizedBox(width: 12),
              Expanded(
                  child: NeonButton('RECEIVE',
                      outlined: true,
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const ReceiveScreen())))),
            ]),
            const SizedBox(height: 24),
            const Glass(
                child: Text(
                    'Connection: Auto\nLocal Wi-Fi pehle, phir Internet (relay fallback). End-to-end encrypted.',
                    style: TextStyle(color: muted, height: 1.4))),
          ]),
        ),
      );
}

class SendScreen extends StatefulWidget {
  const SendScreen({super.key});
  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  String? file;
  String? ticket;
  String? error;
  bool busy = false;

  Future<void> pick() async {
    final r = await FilePicker.platform.pickFiles();
    if (r != null && r.files.single.path != null) {
      setState(() {
        file = r.files.single.path;
        ticket = null;
        error = null;
      });
    }
  }

  Future<void> start() async {
    setState(() {
      busy = true;
      error = null;
    });
    final dir = (await getApplicationSupportDirectory()).path;
    final f = file!;
    final res = await Isolate.run(() => _nativeSend(dir, f));
    setState(() {
      busy = false;
      if (res.startsWith('OK:')) {
        ticket = res.substring(3);
      } else {
        error = res;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: Colors.transparent, title: const Text('SEND')),
        body: Backdrop(
          child: SingleChildScrollView(
            child: Column(children: [
              Glass(
                  child: Text(file == null ? 'Koi file nahi chuni' : file!.split('/').last,
                      style: const TextStyle(fontWeight: FontWeight.w700))),
              const SizedBox(height: 12),
              NeonButton('FILE CHUNO', outlined: true, onTap: busy ? null : pick),
              const SizedBox(height: 12),
              NeonButton(busy ? 'TAYYAR HO RAHA HAI...' : 'TICKET BANAO',
                  onTap: (file == null || busy) ? null : start),
              if (busy) ...[
                const SizedBox(height: 16),
                const LinearProgressIndicator(color: cyan),
                const SizedBox(height: 8),
                const Text('Badi file mein time lagta hai (hash ban raha hai).',
                    style: TextStyle(color: muted)),
              ],
              if (error != null) ...[
                const SizedBox(height: 16),
                Glass(child: Text(error!, style: const TextStyle(color: Color(0xFFFDA4AF)))),
              ],
              if (ticket != null) ...[
                const SizedBox(height: 16),
                Glass(
                    child: Column(children: [
                  const Text('Receiver ko ye ticket do. App khula rakho.',
                      style: TextStyle(color: green, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(8),
                      child: QrImageView(data: ticket!, size: 200)),
                  const SizedBox(height: 12),
                  SelectableText(ticket!,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: cyan)),
                  const SizedBox(height: 12),
                  NeonButton('COPY TICKET',
                      outlined: true,
                      onTap: () => Clipboard.setData(ClipboardData(text: ticket!))),
                ])),
              ],
            ]),
          ),
        ),
      );
}

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});
  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  final ticketCtl = TextEditingController();
  final nameCtl = TextEditingController(text: 'received_file.txt');
  bool busy = false;
  String? result;
  bool ok = false;

  Future<void> paste() async {
    final d = await Clipboard.getData('text/plain');
    if (d?.text != null) setState(() => ticketCtl.text = d!.text!.trim());
  }

  Future<void> start() async {
    setState(() {
      busy = true;
      result = null;
    });
    final data = (await getApplicationSupportDirectory()).path;
    final save = (await getExternalStorageDirectory())?.path ?? data;
    final out = '$save/${nameCtl.text.trim()}';
    final t = ticketCtl.text.trim();
    final res = await Isolate.run(() => _nativeReceive(data, t, out));
    setState(() {
      busy = false;
      ok = res.startsWith('OK:');
      result = ok ? 'Ho gaya! File saved:\n${res.substring(3)}' : res;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: Colors.transparent, title: const Text('RECEIVE')),
        body: Backdrop(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('TICKET', style: TextStyle(color: cyan, fontWeight: FontWeight.w700, letterSpacing: 2)),
              const SizedBox(height: 8),
              TextField(
                controller: ticketCtl,
                maxLines: 4,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: const InputDecoration(
                    hintText: 'blob... (sender ka ticket)',
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              NeonButton('PASTE', outlined: true, onTap: paste),
              const SizedBox(height: 16),
              const Text('SAVE AS', style: TextStyle(color: cyan, fontWeight: FontWeight.w700, letterSpacing: 2)),
              const SizedBox(height: 8),
              TextField(
                controller: nameCtl,
                decoration: const InputDecoration(border: OutlineInputBorder()),
              ),
              const SizedBox(height: 16),
              NeonButton(busy ? 'DOWNLOAD HO RAHA HAI...' : 'START DOWNLOAD',
                  onTap: busy ? null : start),
              if (busy) ...[
                const SizedBox(height: 16),
                const LinearProgressIndicator(color: cyan),
              ],
              if (result != null) ...[
                const SizedBox(height: 16),
                Glass(
                    child: SelectableText(result!,
                        style: TextStyle(color: ok ? green : const Color(0xFFFDA4AF)))),
              ],
            ]),
          ),
        ),
      );
}
