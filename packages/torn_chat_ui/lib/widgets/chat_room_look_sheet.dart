import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../models/chat_person.dart';
import '../models/chat_room_look.dart';
import '../models/chat_rooms.dart';
import '../providers/chat_image_upload.dart';
import '../providers/chat_prefs.dart';
import 'chat_person_widgets.dart';
import 'chat_player_room_widgets.dart';
import 'chat_room_icon_picker.dart';
import 'chat_scope.dart';
import 'chat_toast.dart';
import 'chat_widgets.dart';

Future<void> showChatRoomLook(BuildContext context, ChatRoom room) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _RoomLookSheet(room: room, runtime: ChatScope.read(context)),
);

class _RoomLookSheet extends StatefulWidget {
  const _RoomLookSheet({required this.room, required this.runtime});

  final ChatRoom room;
  final ChatRuntime runtime;

  @override
  State<_RoomLookSheet> createState() => _RoomLookSheetState();
}

class _RoomLookSheetState extends State<_RoomLookSheet> {
  bool _picking = false;

  ChatRoomLook get _look => widget.runtime.prefs.lookOf(widget.room.id);

  void _save(ChatRoomLook look) => widget.runtime.prefs.setRoomLook(widget.room.id, look);

  Future<void> _pickIcon() async {
    final icon = await showChatRoomIconPicker(context, _look.icon);
    if (icon != null) _save(_look.copyWith(icon: () => icon, photo: () => null));
  }

  Future<void> _pickPhoto() async {
    setState(() => _picking = true);
    String? photo;
    var cancelled = false;
    try {
      final bytes = (await ChatImageUpload().pick(fromFiles: false))?.bytes;
      cancelled = bytes == null;
      if (bytes != null) photo = await widget.runtime.roomPhotos.add(bytes);
    } catch (_) {
      photo = null;
    }
    if (photo != null) _save(_look.copyWith(photo: () => photo));
    if (photo == null && !cancelled) chatToast('Could not use that picture');
    if (mounted) setState(() => _picking = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final room = widget.room;
    return ListenableBuilder(
      listenable: widget.runtime.prefs,
      builder: (context, _) {
        final look = _look;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  leading: ChatRoomAvatar(room: room, size: 48),
                  title: Text('Customize ${room.name}'),
                  subtitle: const Text('To find it faster. Only you see this, the room stays the same for others'),
                  trailing: look.isEmpty
                      ? null
                      : TextButton(onPressed: () => _save(ChatRoomLook.none), child: const Text('Reset')),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _picking ? null : _pickIcon,
                        icon: const Icon(Icons.emoji_symbols_rounded),
                        label: const Text('Choose icon'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _picking ? null : _pickPhoto,
                        icon: _picking ? const ChatRoomSpinner(size: 18) : const Icon(Icons.image_outlined),
                        label: const Text('Choose picture'),
                      ),
                      if (look.photo != null)
                        TextButton(
                          onPressed: () => _save(look.copyWith(photo: () => null)),
                          child: const Text('Remove picture'),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text('Color', style: theme.textTheme.titleSmall),
                ),
                ChatSwatches(
                  options: ChatPersonStyle.nameColors,
                  unset: 'Same as the room',
                  selected: chatHexColor(look.color),
                  onPick: (c) => _save(look.copyWith(color: () => chatColorHex(c))),
                ),
                if (room.type == ChatRoomType.custom) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text('Where it goes', style: theme.textTheme.titleSmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final (place, label) in const [
                          (null, 'Same as other rooms'),
                          (ChatGlobalsPlacement.top, 'On top'),
                          (ChatGlobalsPlacement.mixed, 'By activity'),
                          (ChatGlobalsPlacement.tab, 'Social tab'),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: widget.runtime.prefs.roomPlacement[room.id] == place,
                            onSelected: (_) => widget.runtime.prefs.setRoomPlacement(room.id, place),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
