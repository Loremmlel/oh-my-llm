import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oh_my_llm/core/constants/app_layout_tokens.dart';
import 'package:oh_my_llm/features/media/application/media_library_session_controller.dart';
import 'package:oh_my_llm/features/media/application/models/media_resource.dart';
import 'package:oh_my_llm/features/media/application/models/media_resource_request.dart';
import 'package:oh_my_llm/features/media/presentation/pages/image_viewer_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/test_harness.dart';
import '../../helpers/fake_media_library.dart';
import '../../helpers/media_test_helpers.dart';

/// 构建一组用于测试的图片懒资源请求。
List<MediaAssetRequest> _imageRequests(int count) {
  return List.generate(
    count,
    (i) => MediaAssetRequest(
      kind: MediaAssetKind.image,
      relativePath: '/test/photo_${i + 1}.jpg',
    ),
  );
}

/// 为全部请求配置远端资源结果的库；测试环境 mock HTTP 恒返回 400，
/// 解码失败经 errorBuilder 呈现 broken-image 状态。
FakeMediaLibrary _libraryWithImages(int count) {
  final library = FakeMediaLibrary();
  for (final request in _imageRequests(count)) {
    library.assetResults[request] = NetworkMediaResource(
      Uri.parse(
        'http://192.168.1.100:8080/api/media/image${request.relativePath}',
      ),
    );
  }
  return library;
}

/// 创建设置默认值的 SharedPreferences 方便快捷。
Future<SharedPreferences> _testPrefs() async {
  SharedPreferences.setMockInitialValues({});
  return SharedPreferences.getInstance();
}

void main() {
  // ── 静态渲染 ──────────────────────────────────────────────────

  group('静态渲染', () {
    testWidgets('图片加载失败时显示错误状态', (tester) async {
      final prefs = await _testPrefs();
      await pumpTestApp(
        tester,
        preferences: prefs,
        extraOverrides: [
          mediaLibrarySessionProvider.overrideWith(
            () => PreActivatedMediaLibrarySessionController(
              _libraryWithImages(3),
            ),
          ),
        ],
        child: ImageViewerPage(imageRequests: _imageRequests(3)),
      );

      // 帧 1：资源解析完成并渲染网络图；帧 2：mock HTTP 400 触发解码
      // 失败，errorBuilder 的 postFrame 回调把错误状态置位
      await tester.pump();
      await tester.pump();

      // broken_image 图标和文字应出现
      expect(find.byIcon(Icons.broken_image), findsOneWidget);
      expect(find.text('图片加载失败'), findsOneWidget);
    });
  });

  // ── 手势 ──────────────────────────────────────────────────────

  group('手势', () {
    for (final reduced in [false, true]) {
      testWidgets('双击图片${reduced ? '减少动效时立即缩放' : '减速放大'}，再次双击恢复', (
        tester,
      ) async {
        final library = _libraryWithImages(1);
        final url = library.assetResults.values.single.uri.toString();
        final image = await tester.runAsync(() => createTestImage());
        final key = NetworkImage(url, headers: const {});
        imageCache.putIfAbsent(
          key,
          () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: image!)),
          ),
        );
        addTearDown(() => imageCache.evict(key));
        await pumpTestApp(
          tester,
          preferences: await _testPrefs(),
          extraOverrides: [
            mediaLibrarySessionProvider.overrideWith(
              () => PreActivatedMediaLibrarySessionController(library),
            ),
          ],
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: ImageViewerPage(imageRequests: _imageRequests(1)),
          ),
        );
        await tester.pumpAndSettle();
        final viewer = find.byType(InteractiveViewer);
        final transform = tester
            .widget<InteractiveViewer>(viewer)
            .transformationController!;
        Future<void> doubleTap() async {
          await tester.tap(viewer);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tap(viewer);
          await tester.pump();
        }

        await doubleTap();
        if (reduced) {
          expect(transform.value.getMaxScaleOnAxis(), 2.5);
        } else {
          await tester.pump(AppAnimations.panelTransition ~/ 2);
          expect(
            transform.value.getMaxScaleOnAxis(),
            inExclusiveRange(1.75, 2.5),
          );
        }
        await doubleTap();
        await tester.pumpAndSettle();
        expect(transform.value, Matrix4.identity());
      });
    }

    testWidgets('从指定第三张打开，滑动后显示第四张计数', (tester) async {
      final prefs = await _testPrefs();
      await pumpTestApp(
        tester,
        preferences: prefs,
        viewportSize: const Size(400, 800),
        extraOverrides: [
          mediaLibrarySessionProvider.overrideWith(
            () => PreActivatedMediaLibrarySessionController(
              _libraryWithImages(5),
            ),
          ),
        ],
        child: ImageViewerPage(
          imageRequests: _imageRequests(5),
          initialIndex: 2,
        ),
      );
      await tester.pump(); // 让资源解析完成并渲染网络图

      expect(find.text('3 / 5'), findsOneWidget);

      // 从非零初始页继续翻页。
      await tester.fling(find.byType(PageView), const Offset(-200, 0), 1000);
      await tester.pumpAndSettle();

      expect(find.text('4 / 5'), findsOneWidget);
    });
  });

  // ── 页面状态 ──────────────────────────────────────────────────

  group('页面状态', () {
    testWidgets('顶部关闭按钮以关闭图片语义退出页面', (tester) async {
      final prefs = await _testPrefs();
      await pumpTestApp(
        tester,
        preferences: prefs,
        extraOverrides: [
          mediaLibrarySessionProvider.overrideWith(
            () => PreActivatedMediaLibrarySessionController(
              _libraryWithImages(3),
            ),
          ),
        ],
        child: ImageViewerPage(imageRequests: _imageRequests(3)),
      );

      // 顶部按钮是 modal 关闭语义：Icons.close + tooltip「关闭图片」，
      // 与 Android 系统返回的 dismiss 语义一致。
      expect(find.byIcon(Icons.close), findsOneWidget);
      expect(find.byTooltip('关闭图片'), findsOneWidget);

      // 点击关闭
      await tester.tap(find.byTooltip('关闭图片'));
      await tester.pumpAndSettle();

      // ImageViewerPage 是路由承载的页面，pop 后应返回父页面。
      // 在测试中作为唯一页面，pop 后不再有 ImageViewerPage 的内容。
      expect(find.byTooltip('关闭图片'), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
    });
  });
}
