import 'package:flutter/material.dart';

class PokemonTile extends StatelessWidget {
  final String name;
  final String subtitle;
  final String evo;
  final bool checked;
  final ValueChanged<bool> onToggle;

  const PokemonTile({
    super.key,
    required this.name,
    required this.subtitle,
    this.evo = '',
    required this.checked,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      elevation: 0,
      color: checked ? const Color(0xFFF3F4F6) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: checked ? const Color(0xFFE5E7E9) : const Color(0xFFE5E7E9),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onToggle(!checked),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              // 大きなチェックボックス風
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: checked ? const Color(0xFFDCFCE7) : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: checked ? const Color(0xFF16A34A) : const Color(0xFFE5E7E9),
                    width: 2,
                  ),
                ),
                child: checked
                    ? const Icon(Icons.check, color: Color(0xFF16A34A), size: 26)
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: checked ? const Color(0xFF6B7280) : const Color(0xFF1A1C21),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF6B7280),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (evo.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        evo,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF9CA3AF),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
