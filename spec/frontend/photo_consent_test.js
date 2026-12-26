import assert from "node:assert/strict";
import test from "node:test";

import { withdrawPhotoConsent } from "../../app/frontend/lib/photo_consent.js";

test("the sensitive photos and the acknowledgement are unticked", () => {
  const sensitivePhotos = [ { checked: true }, { checked: false } ];
  const acknowledgement = { checked: true };

  withdrawPhotoConsent({ sensitivePhotos, acknowledgement });

  assert.deepEqual(sensitivePhotos.map((checkbox) => checkbox.checked), [ false, false ]);
  assert.equal(acknowledgement.checked, false);
});

test("a form without sensitive photo or acknowledgement is left alone", () => {
  assert.doesNotThrow(() => withdrawPhotoConsent({ sensitivePhotos: [], acknowledgement: null }));
});
