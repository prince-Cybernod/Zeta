import { LightningElement, api, wire } from 'lwc';
import { loadStyle } from 'lightning/platformResourceLoader';
import { getRecord } from 'lightning/uiRecordApi';
import getCarouselImages from '@salesforce/apex/EventCatalogController.getCarouselImages';
import labelCarouselDotAriaLabel from '@salesforce/label/c.Events_CarouselDotAriaLabel';
import labelCarouselImageAlt from '@salesforce/label/c.Events_CarouselImageAlt';
import labelCarouselPause from '@salesforce/label/c.Events_CarouselPause';
import labelCarouselPlay from '@salesforce/label/c.Events_CarouselPlay';
import ZETA_EVENT_FONTS from '@salesforce/resourceUrl/zetaEventFonts';
import ZETA_EVENT_IMAGES from '@salesforce/resourceUrl/zetaEventImages';
import USER_ID from '@salesforce/user/Id';
import isGuest from '@salesforce/user/isGuest';

// Any dotted path off CurrentUser, e.g. firstName or Contact.MobilePhone.
const TOKEN_PATTERN = /\{!\s*CurrentUser\.([\w.]+)\s*\}/gi;
// Stands in for a token with no value so the cleanup below touches only the
// text around it and never the spacing an admin typed elsewhere.
const NO_NAME = '\uE000';
const ROTATE_MS = 6000;
const SITE_PREFIX = ZETA_EVENT_IMAGES.split('/resource/')[0];

const labels = {
  carouselImageAlt: labelCarouselImageAlt,
  carouselDotAriaLabel: labelCarouselDotAriaLabel,
  carouselPause: labelCarouselPause,
  carouselPlay: labelCarouselPlay
};

function formatLabel(label, values) {
  return values.reduce(
    (text, value, i) => text.replace(`{${i}}`, () => value),
    label
  );
}

export default class EventPageHeader extends LightningElement {
  @api eyebrow;
  @api headline;
  @api subtext;

  @api
  get showPhotos() {
    return this._showPhotos;
  }
  set showPhotos(value) {
    this._showPhotos = value === true || value === 'true';
    this._loadCarouselImages();
    this._startTimer();
  }

  carouselImagePaths = [];
  activeIndex = 0;
  isPaused = false;

  _showPhotos = false;
  _connected = false;
  _imagesRequested = false;
  _user;
  _userError;
  _timer;
  _hovered = false;
  _focused = false;
  _toggled = false;

  connectedCallback() {
    loadStyle(this, `${ZETA_EVENT_FONTS}/fonts.css`).catch(() => {
      // Falls back to the system stacks in --font-body/--font-display.
    });
    this._connected = true;
    this._loadCarouselImages();
    // A visitor who prefers reduced motion starts paused; pressing Play is an
    // explicit choice that overrides it from then on, including on a reconnect.
    if (!this._toggled && this._prefersReducedMotion()) {
      this.isPaused = true;
    }
    this._startTimer();
  }

  disconnectedCallback() {
    this._connected = false;
    this._clearTimer();
  }

  /** Undefined keeps the wire idle: guests cannot read User, and no token means no field is needed. */
  get userRecordId() {
    return !isGuest && this._hasToken ? USER_ID : undefined;
  }

  /** Spanning fields (e.g. User.Contact.MobilePhone) are only valid in optionalFields, and an
   *  unknown or unreadable path is dropped by the server instead of failing the whole request. */
  get optionalFields() {
    return this._tokenPaths.map((path) => `User.${path}`);
  }

  @wire(getRecord, {
    recordId: '$userRecordId',
    optionalFields: '$optionalFields'
  })
  wiredUser({ data, error }) {
    this._user = data;
    this._userError = error;
  }

  get _hasToken() {
    return this._tokenPaths.length > 0;
  }

  get _tokenPaths() {
    const paths = new Set();
    [this.eyebrow, this.headline, this.subtext].forEach((text) => {
      this._matchPaths(text).forEach((path) => paths.add(path));
    });
    return [...paths];
  }

  _matchPaths(text) {
    if (typeof text !== 'string') {
      return [];
    }
    return [...text.matchAll(TOKEN_PATTERN)].map((match) => match[1]);
  }

  get isNameLoading() {
    return !isGuest && this._hasToken && !this._user && !this._userError;
  }

  _resolve(text) {
    if (typeof text !== 'string' || !this._matchPaths(text).length) {
      return text;
    }
    return text
      .replace(TOKEN_PATTERN, (_, field) => this._fieldValue(field) || NO_NAME)
      .replace(/^\s*\uE000[\s,]*/, '')
      .replace(/,?\s*\uE000(?=\s*(?:[.!?]|$))/g, '')
      .replace(/\s*\uE000/g, '')
      .trim();
  }

  /** Field API names are case-sensitive on the wired record even though admins type merge
   *  fields in camelCase, so each segment is matched against the record's actual keys. */
  _fieldValue(path) {
    let record = this._user;
    const segments = path.split('.');
    for (const segment of segments) {
      if (!record || !record.fields) {
        return null;
      }
      const key = Object.keys(record.fields).find(
        (candidate) => candidate.toLowerCase() === segment.toLowerCase()
      );
      if (!key) {
        return null;
      }
      record = record.fields[key].value;
    }
    return record;
  }

  get resolvedEyebrow() {
    return this._resolve(this.eyebrow);
  }

  get resolvedHeadline() {
    return this._resolve(this.headline);
  }

  get resolvedSubtext() {
    return this._resolve(this.subtext);
  }

  get hasHeadline() {
    return Boolean(this.resolvedHeadline?.trim());
  }

  get hasEyebrow() {
    return Boolean(this.resolvedEyebrow?.trim());
  }

  get hasSubtext() {
    return Boolean(this.resolvedSubtext?.trim());
  }

  get titleClass() {
    return this.isNameLoading ? 'hero-title hero-title--loading' : 'hero-title';
  }

  get heroStyle() {
    return `background-image: url(${ZETA_EVENT_IMAGES}/hero-z-pattern.png)`;
  }

  get labels() {
    return labels;
  }

  get heroClassName() {
    return this.hasCarousel || this.hasSingleImage
      ? 'hero hero--photos'
      : 'hero';
  }

  // A carousel is only worth the extra control at 2+ photos; exactly 1 stays a plain image.
  get hasCarousel() {
    return this._showPhotos && this.carouselImagePaths.length >= 2;
  }

  get hasSingleImage() {
    return this._showPhotos && this.carouselImagePaths.length === 1;
  }

  get singleImageUrl() {
    return this._toSiteUrl(this.carouselImagePaths[0]);
  }

  get carouselImages() {
    return this.carouselImagePaths.map((path, index) => ({
      key: index,
      url: this._toSiteUrl(path),
      className:
        index === this.activeIndex
          ? 'hero-rotator-image hero-rotator-image--active'
          : 'hero-rotator-image',
      ariaHidden: index === this.activeIndex ? undefined : 'true'
    }));
  }

  get carouselDots() {
    const count = this.carouselImagePaths.length;
    return this.carouselImagePaths.map((path, index) => ({
      key: index,
      index,
      className:
        index === this.activeIndex
          ? 'hero-rotator-dot hero-rotator-dot--active'
          : 'hero-rotator-dot',
      ariaLabel: formatLabel(labels.carouselDotAriaLabel, [index + 1, count]),
      ariaCurrent: index === this.activeIndex ? 'true' : undefined
    }));
  }

  get toggleLabel() {
    return this.isPaused ? labels.carouselPlay : labels.carouselPause;
  }

  // Requested once, and only when photos are on, so placements that leave them off never call Apex.
  // A missing or errored carousel never blocks the header; it just shows no photos.
  async _loadCarouselImages() {
    if (!this._showPhotos || !this._connected || this._imagesRequested) {
      return;
    }
    this._imagesRequested = true;
    try {
      this.carouselImagePaths = (await getCarouselImages()) || [];
    } catch (error) {
      console.error('Failed to load header carousel images', error);
      this.carouselImagePaths = [];
    }
    this.activeIndex = 0;
    this._startTimer();
  }

  _toSiteUrl(resourcePath) {
    return `${SITE_PREFIX}${resourcePath}`;
  }

  handleDotClick(event) {
    this.activeIndex = Number(event.currentTarget.dataset.index);
    this._startTimer();
  }

  handleToggleClick() {
    this._toggled = true;
    this.isPaused = !this.isPaused;
    this._startTimer();
  }

  handlePointerEnter() {
    this._hovered = true;
    this._clearTimer();
  }

  handlePointerLeave() {
    this._hovered = false;
    this._startTimer();
  }

  handleFocusIn() {
    this._focused = true;
    this._clearTimer();
  }

  // focusout also fires while focus moves between the rotator's own children
  // (dot to dot, dot to toggle); relatedTarget still inside means it hasn't left.
  handleFocusOut(event) {
    if (event.currentTarget.contains(event.relatedTarget)) {
      return;
    }
    this._focused = false;
    this._startTimer();
  }

  _startTimer() {
    this._clearTimer();
    if (!this._canAutoAdvance()) {
      return;
    }
    this._timer = window.setInterval(() => {
      this.activeIndex =
        (this.activeIndex + 1) % this.carouselImagePaths.length;
    }, ROTATE_MS);
  }

  _clearTimer() {
    window.clearInterval(this._timer);
    this._timer = undefined;
  }

  _canAutoAdvance() {
    return (
      this._connected &&
      this.hasCarousel &&
      !this.isPaused &&
      !this._hovered &&
      !this._focused
    );
  }

  _prefersReducedMotion() {
    return !!window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches;
  }
}