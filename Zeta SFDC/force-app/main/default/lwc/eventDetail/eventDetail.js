import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import { loadStyle } from 'lightning/platformResourceLoader';
import getMyRegistrations from '@salesforce/apex/EventCatalogController.getMyRegistrations';
import getPublishedEvent from '@salesforce/apex/EventCatalogController.getPublishedEvent';
import isPastEvent from '@salesforce/apex/EventCatalogController.isPastEvent';
// This module only resolves inside Experience Builder — never add
// lightning__AppPage to this bundle's targets, or it becomes unconstructable.
import basePath from '@salesforce/community/basePath';
import labelAddressHeading from '@salesforce/label/c.Events_AddressHeading';
import labelOpensInNewTab from '@salesforce/label/c.Events_OpensInNewTab';
import labelAllGradesFilter from '@salesforce/label/c.Events_AllGradesFilter';
import labelBackToEvents from '@salesforce/label/c.Events_BackToEvents';
import labelContactUsLink from '@salesforce/label/c.Events_ContactUsLink';
import labelDateTime from '@salesforce/label/c.Events_DateTimeLabel';
import labelDetailLoading from '@salesforce/label/c.Events_DetailLoading';
import labelEventsPageLink from '@salesforce/label/c.Events_EventsPageLink';
import labelGradeBand from '@salesforce/label/c.Events_GradeBandLabel';
import labelLoadError from '@salesforce/label/c.Events_LoadError';
import labelLocation from '@salesforce/label/c.Events_LocationLabel';
import labelNotFound from '@salesforce/label/c.Events_NotFound';
import labelPastEventMessage from '@salesforce/label/c.Events_PastEventMessage';
import labelSoldOutMessage from '@salesforce/label/c.Events_SoldOutMessage';
import labelTryAgain from '@salesforce/label/c.Events_TryAgain';
import PARENT_PORTAL_BASE_URL from '@salesforce/label/c.Parent_Portal_Base_URL';
import ZETA_EVENT_FONTS from '@salesforce/resourceUrl/zetaEventFonts';
import isGuest from '@salesforce/user/isGuest';

const labels = {
  loadError: labelLoadError,
  detailLoading: labelDetailLoading,
  notFound: labelNotFound,
  tryAgain: labelTryAgain,
  backToEvents: labelBackToEvents,
  dateTime: labelDateTime,
  location: labelLocation,
  gradeBand: labelGradeBand,
  addressHeading: labelAddressHeading,
  opensInNewTab: labelOpensInNewTab,
  allGradesFilter: labelAllGradesFilter,
  soldOutMessage: labelSoldOutMessage,
  pastEventMessage: labelPastEventMessage,
  eventsPageLink: labelEventsPageLink,
  contactUsLink: labelContactUsLink
};

// eventCatalog.js's own copy — the two pages fail in the same words.
const LOAD_ERROR = labels.loadError;
const LOADING_MESSAGE = labels.detailLoading;
const NOT_FOUND_MESSAGE = labels.notFound;

const DATE_FORMAT = new Intl.DateTimeFormat('en-US', {
  month: 'long',
  day: 'numeric',
  year: 'numeric'
});

// The label is the site root in production but already ends in /s/ in the
// sandboxes; the portal's pages sit under /s/ either way.
function portalPageUrl(page) {
  const siteRoot = PARENT_PORTAL_BASE_URL.replace(/\/+$/, '').replace(
    /\/s$/,
    ''
  );
  return `${siteRoot}/s/${page}`;
}

const EVENTS_PAGE_LINK = {
  text: labels.eventsPageLink,
  href: portalPageUrl('events')
};
const CONTACT_US_LINK = {
  text: labels.contactUsLink,
  href: portalPageUrl('contactsupport')
};

// Splits a {0}-style label into text and link parts, so each link's text is
// its own label and the sentence around it can be reworded without a deploy.
function messageParts(label, links) {
  return label
    .split(/(\{\d+\})/)
    .filter(Boolean)
    .map((text, key) => {
      const link = links[text.match(/^\{(\d+)\}$/)?.[1]];
      return link
        ? { key, text: link.text, href: link.href, isLink: true }
        : { key, text, isLink: false };
    });
}

const SOLD_OUT_MESSAGE_PARTS = messageParts(labels.soldOutMessage, [
  EVENTS_PAGE_LINK,
  CONTACT_US_LINK
]);
const PAST_EVENT_MESSAGE_PARTS = messageParts(labels.pastEventMessage, [
  EVENTS_PAGE_LINK
]);
const PAST_EVENT_MESSAGE = PAST_EVENT_MESSAGE_PARTS.map(
  (part) => part.text
).join('');

const MAPS_SEARCH_URL = 'https://www.google.com/maps/search/?api=1&query=';

// Google's default Map/Satellite control is too large for this card.
const MAP_OPTIONS = {
  disableDefaultUI: true,
  zoomControl: true
};

/**
 * Shareable landing page for one published event, addressed by the campaign
 * id in the URL. Not-found (a stale link, a mistyped id, or none at all) and
 * a server failure are different states a visitor acts on differently —
 * only one of them is worth a retry.
 */
export default class EventDetail extends LightningElement {
  labels = labels;

  @api hideRegistrationDetails = false;
  @api hideImage = false;

  event = null;
  isPast = false;
  loadError = '';
  campaignId;
  soldOutMessageParts = SOLD_OUT_MESSAGE_PARTS;
  pastEventMessageParts = PAST_EVENT_MESSAGE_PARTS;

  _isLoaded = false;
  _registeredIds = new Set();

  // Register's own sibling page already settled on ?id=; campaignId and
  // recordId are accepted too so this survives a URL shape someone else picks.
  @wire(CurrentPageReference)
  setPageReference(pageRef) {
    this.campaignId =
      pageRef?.state?.id ??
      pageRef?.state?.campaignId ??
      pageRef?.state?.recordId ??
      null;
  }

  @wire(getPublishedEvent, { campaignId: '$campaignId' })
  wiredEvent({ data, error }) {
    if (error) {
      console.error('Event detail failed to load', error);
      this.event = null;
      this.loadError = LOAD_ERROR;
      this._isLoaded = true;
    } else if (data !== undefined) {
      // A resolved wire with no matching event returns data: null — a
      // missing url id reaches this same branch, since the wire is invoked
      // on a null campaignId, just not on an undefined one. data === undefined
      // with no error is the wire's not-yet-resolved call, not a real result.
      this.event = data ? this._enrichEvent(data) : null;
      this.loadError = '';
      this.isPast = false;
      if (!data && this.campaignId) {
        this._loadIsPast(this.campaignId);
        return;
      }
      this._isLoaded = true;
      this._applyRegisteredMark();
    }
  }

  // getPublishedEvent never returns a past event, so its null alone can't
  // tell one from a link that matches nothing. A failure here falls back to
  // not-found, which still links back to the catalog.
  async _loadIsPast(campaignId) {
    try {
      this.isPast = (await isPastEvent({ campaignId })) === true;
    } catch (error) {
      console.error('Past event check failed', error);
    }
    this._isLoaded = true;
  }

  connectedCallback() {
    loadStyle(this, `${ZETA_EVENT_FONTS}/fonts.css`).catch(() => {
      // Falls back to the --font-body/--font-heading system stack below.
    });
    if (!isGuest) {
      this._loadMyRegistrations();
    }
  }

  // getPublishedEvent is cacheable (cached in the browser), so it never marks
  // registration — this imperative call does, client-side, after the fact.
  // A failure here must never block the page: the registered mark is simply
  // absent.
  async _loadMyRegistrations() {
    try {
      const registrations = await getMyRegistrations();
      this._registeredIds = new Set(registrations.map((ev) => ev.id));
      this._applyRegisteredMark();
    } catch (error) {
      console.error('Failed to load my registrations', error);
    }
  }

  _applyRegisteredMark() {
    if (!this.event || !this._registeredIds.has(this.event.id)) {
      return;
    }
    this.event = { ...this.event, isRegistered: true };
  }

  get isLoading() {
    return !this._isLoaded;
  }

  get showRegistrationDetails() {
    return !this.hideRegistrationDetails;
  }

  // Matches eventRegistrationCta's precedence: a registered visitor sees
  // Registered, not Sold Out, so the message would have nothing to sit under.
  get showSoldOutMessage() {
    return !!this.event?.isFull && !this.event?.isRegistered;
  }

  get showImage() {
    return !this.hideImage;
  }

  // Without the image the details stack in one column, narrow enough to sit
  // beside the registration form in a two-column Builder section.
  get layoutClass() {
    return this.hideImage
      ? 'detail-layout detail-layout--stacked'
      : 'detail-layout';
  }

  // A single live region that persists across every state, so a screen
  // reader picks up the change instead of missing content inserted inside a
  // region that was just created (an lwc:if/elseif branch swap does that).
  get statusMessage() {
    if (this.isLoading) return LOADING_MESSAGE;
    if (this.loadError) return this.loadError;
    if (this.isPast) return PAST_EVENT_MESSAGE;
    if (!this.event) return NOT_FOUND_MESSAGE;
    return '';
  }

  get eventsUrl() {
    return `${basePath}/events`;
  }

  get hasAddress() {
    return !!(this.event?.addressStreet || this.event?.addressCity);
  }

  get fullAddress() {
    const ev = this.event;
    const stateAndPostalCode = [ev.addressState, ev.addressPostalCode]
      .filter(Boolean)
      .join(' ');
    return [ev.addressStreet, ev.addressCity, stateAndPostalCode]
      .filter(Boolean)
      .join(', ');
  }

  get addressLinkLabel() {
    return `${this.fullAddress} ${labels.opensInNewTab}`;
  }

  get mapsUrl() {
    return `${MAPS_SEARCH_URL}${encodeURIComponent(this.fullAddress)}`;
  }

  get imageStyle() {
    return `object-position: ${this.event?.imagePosition || 'center'}`;
  }

  get hasImage() {
    return !!this.event?.imageUrl;
  }

  get mapOptions() {
    return MAP_OPTIONS;
  }

  get mapMarkers() {
    const ev = this.event;
    return [
      {
        location: {
          Street: ev.addressStreet,
          City: ev.addressCity,
          State: ev.addressState,
          PostalCode: ev.addressPostalCode,
          Country: ev.addressCountry
        },
        title: ev.name
      }
    ];
  }

  handleRetry() {
    window.location.reload();
  }

  // Per-event display state, matching how eventCatalog.js decorates a card —
  // the two must never drift apart.
  _enrichEvent(ev) {
    const dateLabel = this._formatDate(ev.eventDate);
    return {
      ...ev,
      dateLabel,
      whenLabel: ev.eventTime ? `${dateLabel} · ${ev.eventTime}` : dateLabel,
      gradeBandLabel: this._formatGradeBand(ev)
    };
  }

  _formatDate(isoDate) {
    if (!isoDate) return '';
    return DATE_FORMAT.format(new Date(`${isoDate}T00:00:00`));
  }

  _formatGradeBand(ev) {
    if (ev.isAllGrades || !ev.gradeBand) return labels.allGradesFilter;
    return ev.gradeBand.split(';').filter(Boolean).join(', ');
  }
}