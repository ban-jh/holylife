-- QT 배치 모니터링 메뉴를 시스템 관리 하위에 추가하고 SYS_ADMIN 권한을 부여한다.
-- 기존 운영 DB에서 1회 실행한다. 재실행해도 메뉴/권한이 중복 생성되지 않는다.

INSERT INTO menus (
    parent_id, parent_name, menu_name, menu_code, menu_url,
    depth, sort_order, icon, use_yn, display_yn
)
SELECT
    parent.menu_id,
    parent.menu_name,
    '배치 모니터링',
    'QT_BATCH_MONITOR',
    '/system/batch-monitor',
    2,
    COALESCE((SELECT MAX(child.sort_order) FROM menus child WHERE child.parent_id = parent.menu_id), 0) + 1,
    '📊',
    1,
    1
FROM menus parent
WHERE parent.menu_url = '/system'
  AND NOT EXISTS (
      SELECT 1 FROM menus existing WHERE existing.menu_code = 'QT_BATCH_MONITOR'
  );

-- 프론트엔드의 메뉴 트리 필터가 부모 메뉴 권한도 확인하므로 시스템 루트 권한도 보장한다.
INSERT INTO permissions (role_id, menu_id, can_read, can_write, can_delete)
SELECT r.role_id, parent.menu_id, 1, 1, 0
FROM roles r
JOIN menus parent ON parent.menu_url = '/system'
WHERE r.group_code = 'SYS_ADMIN'
ON DUPLICATE KEY UPDATE
    can_read = 1,
    can_write = 1,
    can_delete = 0;

INSERT INTO permissions (role_id, menu_id, can_read, can_write, can_delete)
SELECT r.role_id, m.menu_id, 1, 1, 0
FROM roles r
CROSS JOIN menus m
WHERE r.group_code = 'SYS_ADMIN'
  AND m.menu_code = 'QT_BATCH_MONITOR'
ON DUPLICATE KEY UPDATE
    can_read = 1,
    can_write = 1,
    can_delete = 0;
