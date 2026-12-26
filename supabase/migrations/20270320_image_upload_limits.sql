-- Raise every bucket that holds a photo so a normal phone photo fits untouched.
--
-- Why: the admin dashboard refused anything over 2 MB and the photo buckets were
-- capped at 2–5 MB, so a 4 MB camera JPEG was rejected before it was ever sent.
-- The fix is a bigger ceiling, not a smaller photo: nothing here re-encodes,
-- resizes or converts an image. A 12 MP phone photo is 3–6 MB, and 15 MB leaves
-- room for a 48 MP shot without letting a video through an image field.
--
-- The MIME allow-lists on these buckets stay exactly as they were, so a video
-- still cannot land in an image bucket whatever its size.
--
-- chat-voice keeps its 5 MB: it holds audio, not photos.
update storage.buckets
   set file_size_limit = 15728640 -- 15 MB
 where id in (
   'documents',
   'avatars',
   'market',
   'service-art',
   'payment-proofs',
   'shipment-proofs',
   'kitchen-photos',
   'trip-proofs',
   'service-images',
   'vehicle-images',
   'school-logos'
 );
