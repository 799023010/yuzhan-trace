// 规则与能力：只放影响语栈行为的规则与能力开关，维护与技术信息不在此页
import 'package:flutter/material.dart';
import '../theme.dart';
import '../theme/components.dart';
import 'settings_m2_sections.dart';

class YzAdvancedSettingsPage extends StatelessWidget {
  const YzAdvancedSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    return Scaffold(
      backgroundColor: p.bg1,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 36),
        children: [
          Row(
            children: [
              YzIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: '返回设置',
                onPressed: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 6),
              Text('规则与能力',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: p.fg0)),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 42),
            child: Text('调整语栈怎么读、怎么找、怎么存；不影响微信原件。',
                style: TextStyle(fontSize: 12, color: p.fg1)),
          ),
          const SizedBox(height: 18),
          const YzCorePolicySections(),
        ],
      ),
    );
  }
}
