// 关于：免责声明唯一前台入口，不占用底栏与启动弹窗
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state.dart';
import '../theme.dart';
import '../theme/components.dart';

class YzAboutPage extends StatelessWidget {
  const YzAboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.yz;
    final c = context.watch<YuzhanController>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 36),
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: p.brandSafe,
                borderRadius: BorderRadius.circular(p.radiusSm),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.chat_bubble, color: p.onPrimary, size: 22),
            ),
            const SizedBox(width: 12),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('语栈 Trace',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                Text('把本机里的微信记录整理成自己的资料库',
                    style: TextStyle(fontSize: 12)),
              ],
            ),
          ],
        ),
        const SizedBox(height: 24),
        _card(context, '免责声明', [
          '本软件仅供本人整理、检索与备份本机微信聊天记录及文件使用，不获利、不对外传播。',
          '本软件只读访问本机微信数据，不会修改、删除或清理微信缓存与原始数据库。',
          '你写的备注、标签、收藏与待办只保存在本机语栈档案里，永不回写到微信；也不会保存或展示你的微信登录凭据。',
          '请自行确保对所使用的聊天记录与文件拥有合法权利，并遵守相关法律与微信服务协议。',
          '因使用本软件产生的任何纠纷或损失，由使用者自行承担。',
        ]),
        _card(context, '它能做什么', [
          '保存 · 把聊天里的图片、文件在本机留一份副本',
          '整理 · 按会话、联系人、日期整理聊天记录',
          '下载 · 把原件复制到本机档案或下载目录',
          '预览 · 直接看图片、听语音、查文件与压缩包',
        ]),
        _card(context, '本机信息', [
          '数据来源：本机微信记录（只读）',
          '档案位置：${c.db.path}',
          '会话 ${c.sessions.length} 个 · 联系人 ${c.contacts.length} 位 · 已整理 ${c.libraryItems.length} 份内容',
        ]),
      ],
    );
  }

  Widget _card(BuildContext context, String title, List<String> lines) {
    final p = context.yz;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: YzCard(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final s in lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(s,
                        style:
                            TextStyle(fontSize: 12, color: p.fg1, height: 1.7)),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
