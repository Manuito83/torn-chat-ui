import 'package:material_ui/material_ui.dart';
import 'chat_scope.dart';

String get alertDmPushText =>
    'Direct messages reach you with ${chatRuntime().platformHost.appName} closed. '
    'Other chats alert only while it is open or just left';

class AlertRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? titleTrailing;
  final bool? value;
  final ValueChanged<bool>? onChanged;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Widget? extra;
  final bool sub;
  final Color? titleColor;
  final bool boldTitle;
  final Color? subtitleColor;

  const AlertRow({
    super.key,
    required this.title,
    this.subtitle,
    this.titleTrailing,
    this.value,
    this.onChanged,
    this.trailing,
    this.onTap,
    this.extra,
    this.sub = false,
    this.titleColor,
    this.boldTitle = false,
    this.subtitleColor,
  });

  @override
  Widget build(BuildContext context) {
    final muted = DefaultTextStyle.of(context).style.color?.withValues(alpha: 0.78);
    final Widget? control =
        trailing ??
        (value != null
            ? Switch(
                value: value!,
                onChanged: onChanged,
                activeThumbColor: Colors.white,
                activeTrackColor: Colors.green[600],
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              )
            : null);
    final VoidCallback? tap = onTap ?? (value != null && onChanged != null ? () => onChanged!(!value!) : null);
    final toggle = trailing == null && value != null && onTap == null;

    final row = InkWell(
      onTap: tap,
      excludeFromSemantics: toggle,
      child: Padding(
        padding: EdgeInsets.fromLTRB(sub ? 24 : 14, 9, 10, 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 2,
                    children: [
                      if (sub)
                        Container(
                          width: 6,
                          height: 6,
                          margin: const EdgeInsets.only(right: 2),
                          decoration: BoxDecoration(color: Colors.blueGrey[300], shape: BoxShape.circle),
                        ),
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: sub ? 13.5 : 14.5,
                          color: titleColor,
                          fontWeight: boldTitle ? FontWeight.bold : null,
                        ),
                      ),
                      if (titleTrailing != null) titleTrailing!,
                    ],
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: EdgeInsets.only(top: 2, left: sub ? 14 : 0),
                      child: Text(
                        subtitle!,
                        style: TextStyle(fontSize: 11.5, height: 1.3, color: subtitleColor ?? muted),
                      ),
                    ),
                  if (extra != null)
                    Padding(
                      padding: EdgeInsets.only(top: 6, left: sub ? 14 : 0),
                      child: extra!,
                    ),
                ],
              ),
            ),
            if (control != null) ...[const SizedBox(width: 8), toggle ? ExcludeSemantics(child: control) : control],
          ],
        ),
      ),
    );
    if (!toggle) return row;
    // Row is the switch for readers
    return Semantics(container: true, toggled: value, enabled: onChanged != null, onTap: tap, child: row);
  }
}
