import 'package:material_ui/material_ui.dart';

import '../models/chat_models.dart';
import '../models/chat_room_form.dart';
import '../models/chat_room_look.dart';
import '../models/chat_rooms.dart';
import '../providers/chat_player_rooms.dart';
import 'chat_player_room_widgets.dart';
import 'chat_room_icon_picker.dart';
import 'chat_scope.dart';
import 'chat_toast.dart';
import 'chat_widgets.dart';

/// Answers the id of a new room
Future<String?> showChatRoomForm(BuildContext context, {ChatRoom? room}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _RoomFormSheet(room: room, rooms: ChatScope.read(context).playerRooms),
);

class _RoomFormSheet extends StatefulWidget {
  const _RoomFormSheet({required this.room, required this.rooms});

  final ChatRoom? room;
  final ChatPlayerRooms rooms;

  @override
  State<_RoomFormSheet> createState() => _RoomFormSheetState();
}

class _RoomFormSheetState extends State<_RoomFormSheet> {
  late final TextEditingController _name = TextEditingController(text: widget.room?.name ?? '');
  late final TextEditingController _about = TextEditingController(text: widget.room?.description ?? '');
  late ChatRoomAccess _access = widget.room?.access ?? ChatRoomAccess.public;
  late String? _icon = widget.room?.icon;
  late String? _color = widget.room?.color;
  late Future<ChatRoomResult<List<List<String>>>> _colors = widget.rooms.colors();

  bool _sending = false;
  bool _nameTouched = false;
  String? _refused;

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  ChatRoomDraft? get _draft => chatRoomDraft(
    widget.room,
    name: _name.text,
    description: _about.text,
    access: _access,
    icon: _icon,
    color: _color,
  );

  Future<void> _pickIcon() async {
    final picked = await showChatRoomIconPicker(context, _icon);
    if (picked != null && mounted) setState(() => _icon = picked);
  }

  Future<void> _submit() async {
    final draft = _draft;
    if (_sending || draft == null || chatRoomNameProblem(_name.text) != null) return;
    setState(() {
      _sending = true;
      _refused = null;
    });
    final rooms = widget.rooms;
    final before = widget.room;
    final name = _name.text.trim();
    String? opened;
    ChatRoomError? error;
    if (before == null) {
      final result = await rooms.create(draft);
      error = result.error;
      final id = result.value?.id;
      if (id != null && await rooms.whenListed(id)) opened = id;
    } else {
      error = await rooms.update(before.id, draft);
    }
    final refused = error == null
        ? null
        : [error.textFor(name), if (before == null && error.outcomeUnknown) 'Check your chats before trying again'].join('\n');
    if (refused != null && mounted) {
      return setState(() {
        _sending = false;
        _refused = refused;
      });
    }
    if (refused != null) return chatToast(refused, seconds: 4);
    chatToast(before == null ? '$name created' : 'Room updated');
    if (mounted) Navigator.pop(context, opened);
  }

  Widget _colorRow(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget dot(String? hex) {
      final selected = (hex ?? '') == (_color ?? '');
      return InkResponse(
        radius: 22,
        onTap: _sending ? null : () => setState(() => _color = hex),
        child: Semantics(
          label: hex ?? 'Default color',
          selected: selected,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: chatHexColor(hex) ?? scheme.surfaceContainerHighest,
              shape: BoxShape.circle,
              border: Border.all(color: selected ? scheme.onSurface : scheme.outlineVariant, width: selected ? 3 : 1),
            ),
            child: hex == null
                ? Icon(Icons.format_color_reset_rounded, size: 16, color: scheme.onSurfaceVariant)
                : null,
          ),
        ),
      );
    }

    return FutureBuilder(
      future: _colors,
      builder: (context, snapshot) {
        final result = snapshot.data;
        if (result == null) return const Align(alignment: Alignment.centerLeft, child: ChatRoomSpinner());
        final rows = result.value;
        if (rows == null) {
          return Row(
            children: [
              Expanded(child: Text(result.error!.message)),
              TextButton(
                onPressed: () => setState(() => _colors = widget.rooms.colors()),
                child: const Text('Try again'),
              ),
            ],
          );
        }
        final seen = <String>{};
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            dot(null),
            for (final hex in rows.expand((r) => r))
              if (chatHexColor(hex) != null && seen.add(hex)) dot(hex),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final soft = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final editing = widget.room != null;
    final nameProblem = _nameTouched ? chatRoomNameProblem(_name.text) : null;
    final ready = !_sending && _draft != null && chatRoomNameProblem(_name.text) == null;
    final preview = ChatRoom(
      id: widget.room?.id ?? '',
      name: _name.text,
      type: ChatRoomType.custom,
      icon: _icon,
      color: _color,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(editing ? 'Room settings' : 'Create room', style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tooltip(
                  message: 'Change icon',
                  child: InkResponse(
                    onTap: _sending ? null : _pickIcon,
                    child: ChatRoomAvatar(room: preview, size: 52, look: ChatRoomLook.none),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: TextField(
                    controller: _name,
                    enabled: !_sending,
                    maxLength: chatRoomNameMax,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() => _nameTouched = true),
                    decoration: InputDecoration(labelText: 'Room name', errorText: nameProblem),
                  ),
                ),
              ],
            ),
            TextField(
              controller: _about,
              enabled: !_sending,
              maxLength: chatRoomDescriptionMax,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ChatRoomAccess>(
                showSelectedIcon: false,
                segments: [
                  for (final access in ChatRoomAccess.values)
                    ButtonSegment(value: access, label: Text(chatRoomAccessName(access))),
                ],
                selected: {_access},
                onSelectionChanged: _sending ? null : (v) => setState(() => _access = v.first),
              ),
            ),
            const SizedBox(height: 6),
            Text(chatRoomAccessHint(_access), style: soft),
            const SizedBox(height: 16),
            Text('Color', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            _colorRow(context),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _sending ? null : _pickIcon,
              icon: const Icon(Icons.emoji_symbols_rounded),
              label: Text(_icon == null ? 'Choose icon' : 'Icon: ${chatRoomIconName(_icon!)}'),
            ),
            if (_refused case final refused?) ...[
              const SizedBox(height: 12),
              Text(refused, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: ready ? _submit : null,
                child: _sending ? const ChatRoomSpinner(size: 18) : Text(editing ? 'Save changes' : 'Create room'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
