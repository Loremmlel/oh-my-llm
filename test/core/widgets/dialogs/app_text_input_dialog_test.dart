import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/widgets/app_text_field.dart';
import 'package:oh_my_llm/core/widgets/dialogs/app_text_input_dialog.dart';

void main() {
  testWidgets('重命名按手机键盘完成后返回去除空白的标题', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<String>(
                  context: context,
                  builder: (_) => const AppTextInputDialog(
                    title: '重命名会话',
                    decoration: InputDecoration(labelText: '会话标题'),
                    initialValue: '旧标题',
                  ),
                );
              },
              child: const Text('打开重命名'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开重命名'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(AppTextField, '会话标题'),
      '  新标题  ',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(result, '新标题');
    expect(find.text('打开重命名'), findsOneWidget);
    expect(find.text('保存'), findsNothing);
  });
}
