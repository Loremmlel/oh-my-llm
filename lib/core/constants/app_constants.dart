/// 可选的每页条数。
const List<int> appPageSizeOptions = <int>[10, 20, 50];

/// 默认每页条数。
const int appDefaultPageSize = 20;

/// 由总条数与容量推导总页数；容量非法（<= 0）时为 0。
int totalPagesForItems(int totalItems, int pageSize) =>
    pageSize <= 0 ? 0 : (totalItems / pageSize).ceil();

/// 把请求页码夹取到 [1, totalPages]；总页数为 0（空数据）时归一为 1。
///
/// `AppPaginationState` 构造器因 const 约束保留同语义的内联表达式，
/// 两者的一致性由 app_pagination_state_test 的参数化用例锁定。
int clampPageToValidRange(int page, int totalPages) => totalPages <= 0
    ? 1
    : page < 1
    ? 1
    : (page > totalPages ? totalPages : page);

/// 应用内保留的固定实体常量。
///
/// 这些实体以真实数据行存在，不可被用户创建、重命名或删除。
/// 常量放在 core 供 persistence 与各 feature 共同引用；
/// core persistence 不 import 任何 feature，依赖方向保持单向。
abstract final class AppReservedEntities {
  /// 系统"未分类"收藏夹的固定 ID；全新安装与旧库迁移都以它播种。
  static const String uncategorizedFavoriteCollectionId =
      '__uncategorized_favorites__';

  /// 系统"未分类"收藏夹的固定显示名；普通收藏夹禁止使用该名称。
  static const String uncategorizedFavoriteCollectionName = '未分类';
}

/// 历史消息/收藏缺少模型来源信息时使用的兜底显示名称。
const String anonymousAssistantModelDisplayName = '匿名模型';

/// 对外品牌名称独立于包名、存储目录和协议标识，改名不改变已有数据身份。
final class AppIdentity {
  const AppIdentity._();

  static const displayName = '四月';
  static const latinName = 'Siyue';
}

/// 跨 feature 可复用的布局密度语义；不对应全局状态。
enum AppLayoutDensity { compact, standard, comfortable }
