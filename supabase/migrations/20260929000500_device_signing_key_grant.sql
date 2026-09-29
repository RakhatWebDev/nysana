-- nysana:migration expand
-- Fix wave 2, раунд правок 1 (замечание ревью): явный grant новой
-- публичной функции, как у остальных RPC (20260924001800_devices_leases.sql),
-- а не через права по умолчанию схемы. register_device(text,
-- device_platform, text) получил свой в 20260929000400_device_session.sql.
grant execute on function public.device_signing_key(uuid, uuid) to authenticated;
