import 'package:material_ui/material_ui.dart';

import '../models/chat_room_form.dart';
import 'chat_room_icon.dart';

Future<String?> showChatRoomIconPicker(BuildContext context, String? current) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _IconPickerSheet(current: current),
);

class _IconPickerSheet extends StatefulWidget {
  const _IconPickerSheet({required this.current});

  final String? current;

  @override
  State<_IconPickerSheet> createState() => _IconPickerSheetState();
}

class _IconPickerSheetState extends State<_IconPickerSheet> {
  late List<String> _keys = chatRoomIconsMatching('');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                onChanged: (text) => setState(() => _keys = chatRoomIconsMatching(text)),
                decoration: InputDecoration(
                  hintText: 'Search icons',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                ),
              ),
            ),
            Expanded(
              child: _keys.isEmpty
                  ? const Center(child: Text('No icons found'))
                  : GridView.builder(
                      padding: EdgeInsets.fromLTRB(12, 4, 12, MediaQuery.paddingOf(context).bottom + 16),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 56),
                      itemCount: _keys.length,
                      itemBuilder: (context, index) {
                        final key = _keys[index];
                        final selected = key == widget.current;
                        return Tooltip(
                          message: chatRoomIconName(key),
                          child: InkResponse(
                            radius: 26,
                            onTap: () => Navigator.pop(context, key),
                            child: Container(
                              margin: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: selected ? scheme.primaryContainer : null,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: ChatRoomIcon(
                                icon: key,
                                size: 28,
                                color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
