// A consent given for one audience does not hold for another (DESIGN.md
// §19.35): a profile change unticks the sensitive photos and withdraws the
// acknowledgement. The other photos keep the owner's choice.
export function withdrawPhotoConsent({ sensitivePhotos, acknowledgement }) {
  for (const checkbox of sensitivePhotos) checkbox.checked = false;
  if (acknowledgement) acknowledgement.checked = false;
}
