-- Admin control over home service cards: image and its position.
alter table public.services
  add column if not exists image_position text not null default 'background';

alter table public.services
  drop constraint if exists services_image_position_check;

alter table public.services
  add constraint services_image_position_check
  check (image_position in ('background', 'top', 'left', 'right', 'none'));

comment on column public.services.image_position is
  'Where the service image is rendered on the rider home card: background, top, left, right, or none.';