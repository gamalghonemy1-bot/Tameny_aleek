import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/repo.dart';
import 'locations_screen.dart';

class ParentHome extends StatelessWidget {
  final Map<String, dynamic> user;
  const ParentHome({super.key, required this.user});

  Future<void> _addChild(BuildContext context) async {
    String code;
    try {
      code = await Repo.createPairingCode();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Repo.error(e))));
      }
      return;
    }
    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('كود ربط الابن'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('أدخل هذا الكود في تطبيق الابن خلال 15 دقيقة (يُستخدم مرة واحدة):'),
          const SizedBox(height: 16),
          SelectableText(code,
              style: const TextStyle(fontSize: 32, letterSpacing: 4, fontWeight: FontWeight.bold)),
        ]),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            child: const Text('نسخ'),
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('تم')),
        ],
      ),
    );
  }

  Future<void> _unlink(BuildContext context, String childId, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('إلغاء ربط $name؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('تراجع')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('إلغاء الربط')),
        ],
      ),
    );
    if (ok == true) await Repo.unlinkChild(childId);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text('أهلاً ${user['name']}'),
          actions: [
            IconButton(
              tooltip: 'المواقع الآمنة',
              icon: const Icon(Icons.place),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => LocationsScreen(fid: user['family_id'] as String))),
            ),
            IconButton(icon: const Icon(Icons.logout), onPressed: Repo.logout),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _addChild(context),
          icon: const Icon(Icons.person_add),
          label: const Text('إضافة ابن'),
        ),
        body: StreamBuilder<List<Map<String, dynamic>>>(
          stream: Repo.children(user['family_id'] as String),
          builder: (_, snap) {
            final rows = snap.data ?? [];
            if (rows.isEmpty) {
              return const Center(
                  child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('لم تضف أي ابن بعد.\nاضغط «إضافة ابن» للحصول على كود الربط.',
                    textAlign: TextAlign.center),
              ));
            }
            return ListView(children: [
              for (final c in rows)
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.child_care)),
                  title: Text(c['name']),
                  subtitle: const Text('مرتبط'),
                  trailing: IconButton(
                    icon: const Icon(Icons.link_off),
                    onPressed: () => _unlink(context, c['child_id'], c['name']),
                  ),
                ),
            ]);
          },
        ),
      );
}
