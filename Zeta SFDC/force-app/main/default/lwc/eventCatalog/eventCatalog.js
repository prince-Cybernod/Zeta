import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { loadStyle } from 'lightning/platformResourceLoader';
import { getPicklistValues } from 'lightning/uiObjectInfoApi';
import { refreshApex } from '@salesforce/apex';
import getCarouselImages from '@salesforce/apex/EventCatalogController.getCarouselImages';
import getEventFilterOptions from '@salesforce/apex/EventCatalogController.getEventFilterOptions';
import getMyRegistrations from '@salesforce/apex/EventCatalogController.getMyRegistrations';
import getPublishedEvents from '@salesforce/apex/EventCatalogController.getPublishedEvents';
import labelAllBoroughsFilter from '@salesforce/label/c.Events_AllBoroughsFilter';
import labelAllDatesFilter from '@salesforce/label/c.Events_AllDatesFilter';
import labelAllEventsHeading from '@salesforce/label/c.Events_AllEventsHeading';
import labelAllGradesFilter from '@salesforce/label/c.Events_AllGradesFilter';
import labelAllSchoolsFilter from '@salesforce/label/c.Events_AllSchoolsFilter';
import labelAllTypesFilter from '@salesforce/label/c.Events_AllTypesFilter';
import labelBoroughFilter from '@salesforce/label/c.Events_BoroughFilterLabel';
import labelCarouselDotAriaLabel from '@salesforce/label/c.Events_CarouselDotAriaLabel';
import labelCarouselImageAlt from '@salesforce/label/c.Events_CarouselImageAlt';
import labelCarouselPause from '@salesforce/label/c.Events_CarouselPause';
import labelCarouselPlay from '@salesforce/label/c.Events_CarouselPlay';
import labelCatalogLoading from '@salesforce/label/c.Events_CatalogLoading';
import labelClearAllFilters from '@salesforce/label/c.Events_ClearAllFilters';
import labelClearBoroughFilter from '@salesforce/label/c.Events_ClearBoroughFilter';
import labelClearDateFilter from '@salesforce/label/c.Events_ClearDateFilter';
import labelClearGradeFilter from '@salesforce/label/c.Events_ClearGradeFilter';
import labelClearSchoolFilter from '@salesforce/label/c.Events_ClearSchoolFilter';
import labelClearSearchFilter from '@salesforce/label/c.Events_ClearSearchFilter';
import labelClearTypeFilter from '@salesforce/label/c.Events_ClearTypeFilter';
import labelCommunityTileAriaLabel from '@salesforce/label/c.Events_CommunityTileAriaLabel';
import labelCommunityTileDescription from '@salesforce/label/c.Events_CommunityTileDescription';
import labelCommunityTileEyebrow from '@salesforce/label/c.Events_CommunityTileEyebrow';
import labelCommunityTileTitle from '@salesforce/label/c.Events_CommunityTileTitle';
import labelDateFilter from '@salesforce/label/c.Events_DateFilterLabel';
import labelDateRangeClear from '@salesforce/label/c.Events_DateRangeClear';
import labelDateRangeDialog from '@salesforce/label/c.Events_DateRangeDialogLabel';
import labelDateRangeFrom from '@salesforce/label/c.Events_DateRangeFrom';
import labelDateRangeTo from '@salesforce/label/c.Events_DateRangeTo';
import labelEmptyFiltered from '@salesforce/label/c.Events_EmptyFiltered';
import labelEmptyNone from '@salesforce/label/c.Events_EmptyNone';
import labelEventTypeFilter from '@salesforce/label/c.Events_EventTypeFilterLabel';
import labelExploreEventsHeading from '@salesforce/label/c.Events_ExploreEventsHeading';
import labelGradeFilter from '@salesforce/label/c.Events_GradeFilterLabel';
import labelLoadError from '@salesforce/label/c.Events_LoadError';
import labelResultsCountMany from '@salesforce/label/c.Events_ResultsCountMany';
import labelResultsCountOne from '@salesforce/label/c.Events_ResultsCountOne';
import labelSchoolFilter from '@salesforce/label/c.Events_SchoolFilterLabel';
import labelSearchFilter from '@salesforce/label/c.Events_SearchFilterLabel';
import labelSearchPlaceholder from '@salesforce/label/c.Events_SearchPlaceholder';
import labelTourTileAriaLabel from '@salesforce/label/c.Events_TourTileAriaLabel';
import labelTourTileDescription from '@salesforce/label/c.Events_TourTileDescription';
import labelTourTileEyebrow from '@salesforce/label/c.Events_TourTileEyebrow';
import labelTourTileTitle from '@salesforce/label/c.Events_TourTileTitle';
import labelTryAgain from '@salesforce/label/c.Events_TryAgain';
import labelWebinarTileAriaLabel from '@salesforce/label/c.Events_WebinarTileAriaLabel';
import labelWebinarTileDescription from '@salesforce/label/c.Events_WebinarTileDescription';
import labelWebinarTileEyebrow from '@salesforce/label/c.Events_WebinarTileEyebrow';
import labelWebinarTileTitle from '@salesforce/label/c.Events_WebinarTileTitle';
import ZETA_EVENT_FONTS from '@salesforce/resourceUrl/zetaEventFonts';
import ZETA_EVENT_IMAGES from '@salesforce/resourceUrl/zetaEventImages';
import GRADE_FIELD from '@salesforce/schema/Campaign.Grade__c';
import SCHOOL_FIELD from '@salesforce/schema/Campaign.Zeta_School__c';
import isGuest from '@salesforce/user/isGuest';

const labels = {
  loadError: labelLoadError,
  catalogLoading: labelCatalogLoading,
  eventTypeFilter: labelEventTypeFilter,
  gradeFilter: labelGradeFilter,
  schoolFilter: labelSchoolFilter,
  boroughFilter: labelBoroughFilter,
  carouselImageAlt: labelCarouselImageAlt,
  carouselDotAriaLabel: labelCarouselDotAriaLabel,
  carouselPause: labelCarouselPause,
  carouselPlay: labelCarouselPlay,
  dateFilter: labelDateFilter,
  searchFilter: labelSearchFilter,
  searchPlaceholder: labelSearchPlaceholder,
  clearTypeFilter: labelClearTypeFilter,
  clearGradeFilter: labelClearGradeFilter,
  clearSchoolFilter: labelClearSchoolFilter,
  clearBoroughFilter: labelClearBoroughFilter,
  clearDateFilter: labelClearDateFilter,
  clearSearchFilter: labelClearSearchFilter,
  clearAllFilters: labelClearAllFilters,
  dateRangeFrom: labelDateRangeFrom,
  dateRangeTo: labelDateRangeTo,
  dateRangeClear: labelDateRangeClear,
  dateRangeDialog: labelDateRangeDialog,
  allTypesFilter: labelAllTypesFilter,
  allGradesFilter: labelAllGradesFilter,
  allSchoolsFilter: labelAllSchoolsFilter,
  allBoroughsFilter: labelAllBoroughsFilter,
  allDatesFilter: labelAllDatesFilter,
  resultsCountOne: labelResultsCountOne,
  resultsCountMany: labelResultsCountMany,
  emptyFiltered: labelEmptyFiltered,
  emptyNone: labelEmptyNone,
  tryAgain: labelTryAgain,
  exploreEventsHeading: labelExploreEventsHeading,
  allEventsHeading: labelAllEventsHeading,
  tourTileAriaLabel: labelTourTileAriaLabel,
  tourTileEyebrow: labelTourTileEyebrow,
  tourTileTitle: labelTourTileTitle,
  tourTileDescription: labelTourTileDescription,
  webinarTileAriaLabel: labelWebinarTileAriaLabel,
  webinarTileEyebrow: labelWebinarTileEyebrow,
  webinarTileTitle: labelWebinarTileTitle,
  webinarTileDescription: labelWebinarTileDescription,
  communityTileAriaLabel: labelCommunityTileAriaLabel,
  communityTileEyebrow: labelCommunityTileEyebrow,
  communityTileTitle: labelCommunityTileTitle,
  communityTileDescription: labelCommunityTileDescription
};

// Custom Labels only support {0}-style placeholders, not pluralization rules.
function formatLabel(label, values) {
  return values.reduce(
    (text, value, i) => text.replace(`{${i}}`, () => value),
    label
  );
}

const ALL_TYPES = 'All';
const ALL_GRADES = 'All Grades';
const ALL_SCHOOLS = 'All Schools';
const ALL_BOROUGHS = 'All Boroughs';
// The school picklist is reused from the application side and carries values
// that are valid answers there but meaningless as an event filter.
const EXCLUDED_SCHOOLS = new Set(['Waitlisted', 'N/A']);
const FILTER_DEBOUNCE_MS = 200;
const HERO_ROTATE_MS = 6000;
const TYPE_BUCKET_ORDER = ['TOUR', 'WEBINAR', 'COMMUNITY'];
const LOAD_ERROR = labels.loadError;
const LOADING_MESSAGE = labels.catalogLoading;

const DEFAULT_FILTERS = {
  type: ALL_TYPES,
  grade: ALL_GRADES,
  school: ALL_SCHOOLS,
  borough: ALL_BOROUGHS,
  search: '',
  dateStart: '',
  dateEnd: ''
};

const DATE_FORMAT = new Intl.DateTimeFormat('en-US', {
  month: 'long',
  day: 'numeric'
});

const EVENT_DATE_FORMAT = new Intl.DateTimeFormat('en-US', {
  month: 'long',
  day: 'numeric',
  year: 'numeric'
});

// ZETA_EVENT_IMAGES resolves to the site-prefixed path of one resource, e.g.
// /parents/s/resource/1700000000000/zetaEventImages — everything before
// /resource/ is the prefix every other resource path also needs.
const SITE_PREFIX = ZETA_EVENT_IMAGES.split('/resource/')[0];

export default class EventCatalog extends NavigationMixin(LightningElement) {
  labels = labels;

  // Hero copy is editable in Experience Builder so the client can reword it
  // without a deploy. Defaults keep the approved copy when nothing is set.
  @api heroEyebrow = 'Zeta Family Events';
  @api heroTitle = 'Find your next Zeta event';
  @api heroSubtext =
    'Tour a school, join us online, or meet Zeta in your neighborhood.';

  _hideHeroCarousel = false;
  _hideHero = false;

  // Builder switch for the hero photo column. A boolean @api property cannot
  // default to true, so the switch hides rather than shows.
  @api
  get hideHeroCarousel() {
    return this._hideHeroCarousel;
  }
  set hideHeroCarousel(value) {
    this._hideHeroCarousel = value === true || value === 'true';
    this._startHeroTimer();
  }

  // Builder switch for pages that carry their own header component.
  @api
  get hideHero() {
    return this._hideHero;
  }
  set hideHero(value) {
    this._hideHero = value === true || value === 'true';
    this._startHeroTimer();
  }

  loadError = '';
  isRetrying = false;
  showDatePopover = false;

  events = [];
  visibleEvents = [];
  gradeOptions = [];
  eventRecordTypeId;
  schoolOptions = [];
  boroughOptions = [];
  carouselImagePaths = [];
  filters = { ...DEFAULT_FILTERS };
  activeHeroIndex = 0;
  isHeroPaused = false;

  _wiredEvents;
  _wiredFilterOptions;
  _eventsLoaded = false;
  _eventsReady = Promise.resolve();
  _optionsLoaded = false;
  _searchDebounceTimer;
  _pendingFocusRef = null;
  _registeredIds = new Set();
  _heroTimer;
  _heroHovered = false;
  _heroFocused = false;
  _heroToggled = false;

  @wire(getPublishedEvents)
  wiredEvents(result) {
    this._wiredEvents = result;
    const { data, error } = result;
    if (data) {
      // Tracked so handleRetry can await the enrichment, not just refreshApex's promise.
      this._eventsReady = this._loadEvents(data);
    } else if (error) {
      this.events = [];
      this.visibleEvents = [];
      this._recordFailure(error);
      this._eventsLoaded = true;
      this._eventsReady = Promise.resolve();
    }
  }

  // Enriched once per load rather than per render, since a card's display
  // shape depends only on the event, never on the filters.
  async _loadEvents(data) {
    this.events = await Promise.all(data.map((ev) => this._enrichEvent(ev)));
    this._applyRegisteredMarks();
    this.loadError = '';
    this._applyFilters();
    this._eventsLoaded = true;
  }

  // getPublishedEvents is cacheable (cached in the browser), so it never marks
  // registration — this imperative call does, client-side, after the fact.
  // A failure here must never block the catalog: registered marks are simply
  // absent.
  async _loadMyRegistrations() {
    try {
      const registrations = await getMyRegistrations();
      this._registeredIds = new Set(registrations.map((ev) => ev.id));
      this._applyRegisteredMarks();
      this._applyFilters();
    } catch (error) {
      console.error('Failed to load my registrations', error);
    }
  }

  _applyRegisteredMarks() {
    if (!this._registeredIds.size || this.events.length === 0) {
      return;
    }
    this.events = this.events.map((ev) => {
      return this._registeredIds.has(ev.id)
        ? { ...ev, isRegistered: true }
        : ev;
    });
  }

  @wire(getEventFilterOptions)
  wiredFilterOptions(result) {
    this._wiredFilterOptions = result;
    const { data, error } = result;
    if (data) {
      this.eventRecordTypeId = data.eventRecordTypeId;
      this.boroughOptions = data.boroughOptions || [];
    } else if (error) {
      this.boroughOptions = [];
      this._recordFailure(error);
    }
    if (data || error) {
      this._optionsLoaded = true;
    }
  }

  // The grades a family can pick are the Event record type's, not the field's
  // whole value set. A failed read leaves only All Grades rather than failing
  // the catalog.
  @wire(getPicklistValues, {
    recordTypeId: '$eventRecordTypeId',
    fieldApiName: GRADE_FIELD
  })
  wiredGradeValues({ data, error }) {
    if (data) {
      this.gradeOptions = data.values.map(({ label, value }) => ({
        label,
        value
      }));
    } else if (error) {
      this.gradeOptions = [];
    }
  }

  // Same record-type rule as grades: a school the Event record type leaves
  // out never shows, and a failed read leaves only All Schools.
  @wire(getPicklistValues, {
    recordTypeId: '$eventRecordTypeId',
    fieldApiName: SCHOOL_FIELD
  })
  wiredSchoolValues({ data, error }) {
    if (data) {
      this.schoolOptions = data.values
        .filter(({ value }) => !EXCLUDED_SCHOOLS.has(value))
        .map(({ label, value }) => ({ label, value }));
    } else if (error) {
      this.schoolOptions = [];
    }
  }

  // A missing/errored carousel is never worth blocking the hero over — it
  // falls back to no photo column at all.
  @wire(getCarouselImages)
  wiredCarouselImages({ data, error }) {
    if (data) {
      this.carouselImagePaths = data;
    } else if (error) {
      console.error('Failed to load hero carousel images', error);
      this.carouselImagePaths = [];
    }
    this.activeHeroIndex = 0;
    this._startHeroTimer();
  }

  connectedCallback() {
    loadStyle(this, `${ZETA_EVENT_FONTS}/fonts.css`).catch(() => {
      // Falls back to the --font-body/--font-heading system stack below.
    });
    if (!isGuest) {
      this._loadMyRegistrations();
    }
    // A visitor who prefers reduced motion starts paused; pressing Play is an
    // explicit choice that overrides it from then on, including on a reconnect.
    if (!this._heroToggled && this._prefersReducedMotion()) {
      this.isHeroPaused = true;
    }
    this._startHeroTimer();
  }

  disconnectedCallback() {
    window.clearTimeout(this._searchDebounceTimer);
    this._clearHeroTimer();
  }

  renderedCallback() {
    if (this._pendingFocusRef) {
      const ref = this._pendingFocusRef;
      this._pendingFocusRef = null;
      this.refs[ref]?.focus();
    }
  }

  get isLoading() {
    return !this._eventsLoaded || !this._optionsLoaded || this.isRetrying;
  }

  get showContent() {
    return !this.isLoading && !this.loadError;
  }

  // A single live region that persists across every state, so a screen
  // reader picks up the change instead of missing content inserted inside a
  // region that was just created (an lwc:if/elseif branch swap does that).
  // Filtering already announces through resultsCountLabel's own live region,
  // which stays mounted across a filter change — this only covers the load
  // states around it.
  get statusMessage() {
    if (this.isLoading) return LOADING_MESSAGE;
    if (this.loadError) return this.loadError;
    return '';
  }

  get heroStyle() {
    return `background-image: url(${ZETA_EVENT_IMAGES}/hero-z-pattern.png)`;
  }

  // A carousel is only worth the extra control at 2+ photos; exactly 1 keeps
  // a plain <img>, and 0 renders no photo column.
  get hasHeroCarousel() {
    return this._showsHeroPhotos && this.carouselImagePaths.length >= 2;
  }

  get hasSingleHeroImage() {
    return this._showsHeroPhotos && this.carouselImagePaths.length === 1;
  }

  get showHero() {
    return !this._hideHero;
  }

  get exploreClassName() {
    return this._hideHero ? 'explore explore--flush' : 'explore';
  }

  get _showsHeroPhotos() {
    return !this._hideHero && !this._hideHeroCarousel;
  }

  get heroClassName() {
    return this._hideHeroCarousel ? 'hero hero--text-only' : 'hero';
  }

  get singleHeroImageUrl() {
    return this._toSiteUrl(this.carouselImagePaths[0]);
  }

  get heroCarouselImages() {
    return this.carouselImagePaths.map((path, index) => ({
      key: index,
      url: this._toSiteUrl(path),
      className: this._heroImageClassName(index),
      ariaHidden: index === this.activeHeroIndex ? undefined : 'true'
    }));
  }

  get heroCarouselDots() {
    const count = this.carouselImagePaths.length;
    return this.carouselImagePaths.map((path, index) => ({
      key: index,
      index,
      className: this._heroDotClassName(index),
      ariaLabel: formatLabel(labels.carouselDotAriaLabel, [index + 1, count]),
      ariaCurrent: index === this.activeHeroIndex ? 'true' : undefined
    }));
  }

  get heroToggleLabel() {
    return this.isHeroPaused ? labels.carouselPlay : labels.carouselPause;
  }

  _heroImageClassName(index) {
    return index === this.activeHeroIndex
      ? 'hero-rotator-image hero-rotator-image--active'
      : 'hero-rotator-image';
  }

  _heroDotClassName(index) {
    return index === this.activeHeroIndex
      ? 'hero-rotator-dot hero-rotator-dot--active'
      : 'hero-rotator-dot';
  }

  _toSiteUrl(resourcePath) {
    return `${SITE_PREFIX}${resourcePath}`;
  }

  handleHeroDotClick(event) {
    this.activeHeroIndex = Number(event.currentTarget.dataset.index);
    this._startHeroTimer();
  }

  handleHeroToggleClick() {
    this._heroToggled = true;
    this.isHeroPaused = !this.isHeroPaused;
    this._startHeroTimer();
  }

  handleHeroPointerEnter() {
    this._heroHovered = true;
    this._clearHeroTimer();
  }

  handleHeroPointerLeave() {
    this._heroHovered = false;
    this._startHeroTimer();
  }

  handleHeroFocusIn() {
    this._heroFocused = true;
    this._clearHeroTimer();
  }

  // focusout fires while focus moves between the rotator's own children too
  // (dot to dot, dot to toggle) — relatedTarget still inside means it hasn't
  // actually left.
  handleHeroFocusOut(event) {
    if (event.currentTarget.contains(event.relatedTarget)) {
      return;
    }
    this._heroFocused = false;
    this._startHeroTimer();
  }

  _startHeroTimer() {
    this._clearHeroTimer();
    if (!this._canAutoAdvanceHero()) {
      return;
    }
    this._heroTimer = window.setInterval(() => {
      const count = this.carouselImagePaths.length;
      this.activeHeroIndex = (this.activeHeroIndex + 1) % count;
    }, HERO_ROTATE_MS);
  }

  _clearHeroTimer() {
    window.clearInterval(this._heroTimer);
    this._heroTimer = undefined;
  }

  _canAutoAdvanceHero() {
    return (
      this.hasHeroCarousel &&
      !this.isHeroPaused &&
      !this._heroHovered &&
      !this._heroFocused
    );
  }

  _prefersReducedMotion() {
    return !!window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches;
  }

  get dateExpanded() {
    return String(this.showDatePopover);
  }

  // Offers the three categories rather than raw campaign types, and only ones
  // with at least one published event. `selected` is computed per option
  // because a native <select> takes no value attribute — the Explore tiles and
  // the clear buttons both set this filter in code, and the dropdown has to
  // track that without a user interaction.
  get typeSelectOptions() {
    const labelByBucket = new Map(
      this.events.map((ev) => [ev.typeBucket, ev.typeCategoryLabel])
    );
    const present = TYPE_BUCKET_ORDER.filter((bucket) =>
      labelByBucket.has(bucket)
    ).map((bucket) => ({
      value: bucket,
      label: labelByBucket.get(bucket),
      selected: this.filters.type === bucket
    }));
    return [
      {
        label: labels.allTypesFilter,
        value: ALL_TYPES,
        selected: this.filters.type === ALL_TYPES
      },
      ...present
    ];
  }

  get gradeSelectOptions() {
    return [
      {
        label: labels.allGradesFilter,
        value: ALL_GRADES,
        selected: this.filters.grade === ALL_GRADES
      },
      ...this.gradeOptions.map((g) => ({
        ...g,
        selected: this.filters.grade === g.value
      }))
    ];
  }

  get schoolSelectOptions() {
    return [
      {
        label: labels.allSchoolsFilter,
        value: ALL_SCHOOLS,
        selected: this.filters.school === ALL_SCHOOLS
      },
      ...this.schoolOptions.map((s) => ({
        ...s,
        selected: this.filters.school === s.value
      }))
    ];
  }

  get boroughSelectOptions() {
    return [
      {
        label: labels.allBoroughsFilter,
        value: ALL_BOROUGHS,
        selected: this.filters.borough === ALL_BOROUGHS
      },
      ...this.boroughOptions.map((b) => ({
        ...b,
        selected: this.filters.borough === b.value
      }))
    ];
  }

  get resultsCountLabel() {
    const n = this.visibleEvents.length;
    return n === 1
      ? formatLabel(labels.resultsCountOne, [n])
      : formatLabel(labels.resultsCountMany, [n]);
  }

  get showEmptyState() {
    return this.visibleEvents.length === 0;
  }

  get emptyStateMessage() {
    return this.hasActiveFilters ? labels.emptyFiltered : labels.emptyNone;
  }

  get hasActiveFilters() {
    const f = this.filters;
    return (
      f.type !== ALL_TYPES ||
      f.grade !== ALL_GRADES ||
      f.school !== ALL_SCHOOLS ||
      f.borough !== ALL_BOROUGHS ||
      !!f.search ||
      !!f.dateStart ||
      !!f.dateEnd
    );
  }

  get isTypeFilterActive() {
    return this.filters.type !== ALL_TYPES;
  }

  get isGradeFilterActive() {
    return this.filters.grade !== ALL_GRADES;
  }

  get isSchoolFilterActive() {
    return this.filters.school !== ALL_SCHOOLS;
  }

  get isBoroughFilterActive() {
    return this.filters.borough !== ALL_BOROUGHS;
  }

  get isSearchFilterActive() {
    return !!this.filters.search;
  }

  get isDateFilterActive() {
    return !!this.filters.dateStart || !!this.filters.dateEnd;
  }

  get dateFilterLabel() {
    const { dateStart, dateEnd } = this.filters;
    if (!dateStart && !dateEnd) return labels.allDatesFilter;
    if (dateStart && dateEnd) {
      return `${this._formatDate(dateStart)} – ${this._formatDate(dateEnd)}`;
    }
    return this._formatDate(dateStart || dateEnd);
  }

  // Refresh first, since it can recover in place; reload is the fallback,
  // safe here because the error branch has no filter or scroll state to lose.
  async handleRetry() {
    if (this.isRetrying) {
      return;
    }
    this.isRetrying = true;
    try {
      await Promise.all([
        refreshApex(this._wiredEvents),
        refreshApex(this._wiredFilterOptions)
      ]);
      // refreshApex resolving only means the wire re-fired; wait for the
      // enrichment pass that fire kicked off before reading loadError below.
      await this._eventsReady;
    } catch (error) {
      this._recordFailure(error);
    } finally {
      this.isRetrying = false;
    }
    if (this.loadError) {
      this.reloadPage();
    }
  }

  reloadPage() {
    window.location.reload();
  }

  handleTypeChange(event) {
    this._setFilters({ type: event.target.value });
  }

  handleClearType(event) {
    event.stopPropagation();
    this._pendingFocusRef = 'typeSelect';
    this._setFilters({ type: ALL_TYPES });
  }

  handleGradeChange(event) {
    this._setFilters({ grade: event.target.value });
  }

  handleClearGrade(event) {
    event.stopPropagation();
    this._pendingFocusRef = 'gradeSelect';
    this._setFilters({ grade: ALL_GRADES });
  }

  handleSchoolChange(event) {
    this._setFilters({ school: event.target.value });
  }

  handleClearSchool(event) {
    event.stopPropagation();
    this._pendingFocusRef = 'schoolSelect';
    this._setFilters({ school: ALL_SCHOOLS });
  }

  handleBoroughChange(event) {
    this._setFilters({ borough: event.target.value });
  }

  handleClearBorough(event) {
    event.stopPropagation();
    this._pendingFocusRef = 'boroughSelect';
    this._setFilters({ borough: ALL_BOROUGHS });
  }

  handleSearchInput(event) {
    const value = event.target.value;
    window.clearTimeout(this._searchDebounceTimer);
    this._searchDebounceTimer = window.setTimeout(() => {
      this._setFilters({ search: value });
    }, FILTER_DEBOUNCE_MS);
  }

  handleClearSearch(event) {
    event.stopPropagation();
    window.clearTimeout(this._searchDebounceTimer);
    this._pendingFocusRef = 'searchInput';
    this._setFilters({ search: '' });
  }

  handleDateStartChange(event) {
    const dateStart = event.target.value;
    const dateEnd =
      this.filters.dateEnd && dateStart > this.filters.dateEnd
        ? dateStart
        : this.filters.dateEnd;
    this._setFilters({ dateStart, dateEnd });
    this._closeDatePopoverIfRangeComplete(dateStart, dateEnd);
  }

  handleDateEndChange(event) {
    const dateEnd = event.target.value;
    const dateStart =
      this.filters.dateStart && dateEnd < this.filters.dateStart
        ? dateEnd
        : this.filters.dateStart;
    this._setFilters({ dateStart, dateEnd });
    this._closeDatePopoverIfRangeComplete(dateStart, dateEnd);
  }

  handleToggleDatePopover() {
    this.showDatePopover = !this.showDatePopover;
  }

  handleCloseDatePopover() {
    this.showDatePopover = false;
  }

  handleDateFilterKeydown(event) {
    if (event.key === 'Escape' && this.showDatePopover) {
      event.stopPropagation();
      this.showDatePopover = false;
      this.refs.dateFilterButton?.focus();
    }
  }

  handleClearDateFilter(event) {
    event.stopPropagation();
    this.showDatePopover = false;
    this._pendingFocusRef = 'dateFilterButton';
    this._setFilters({ dateStart: '', dateEnd: '' });
  }

  handleClearFilters() {
    this.showDatePopover = false;
    this._pendingFocusRef = 'typeSelect';
    this._setFilters(DEFAULT_FILTERS);
  }

  // A tile reads as current whichever control set the type filter, so it
  // follows the dropdown and Clear All as well as its own click.
  get exploreTiles() {
    const tile = (bucket, modifier) => {
      const isCurrent = this.filters.type === bucket;
      return {
        className: `tile tile--${modifier}${isCurrent ? ' tile--selected' : ''}`,
        ariaCurrent: isCurrent ? 'true' : undefined
      };
    };
    return {
      tour: tile('TOUR', 'tour'),
      webinar: tile('WEBINAR', 'webinar'),
      community: tile('COMMUNITY', 'community')
    };
  }

  handleExploreTileClick(event) {
    this._setFilters({ type: event.currentTarget.dataset.bucket });
    this.refs.eventsSection?.scrollIntoView({
      behavior: this._scrollBehavior,
      block: 'start'
    });
  }

  // The URL has to change for a card to be a shareable direct link, so this
  // navigates to the standalone detail page rather than swapping an in-page view.
  // Only reached for an unmodified click — eventCard lets a modified click fall
  // through to the card's own href instead of dispatching this.
  handleViewDetails(event) {
    const { eventId } = event.detail;
    this[NavigationMixin.Navigate](this._detailPageRef(eventId));
  }

  // The one definition of where an event's detail page lives — both the
  // card's href (via GenerateUrl) and a click's Navigate come from this, so
  // the two can never point at different places.
  _detailPageRef(eventId) {
    return {
      type: 'comm__namedPage',
      attributes: { name: 'Events_Detail__c' },
      state: { id: eventId }
    };
  }

  get _scrollBehavior() {
    return window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches
      ? 'auto'
      : 'smooth';
  }

  _setFilters(changes) {
    this.filters = { ...this.filters, ...changes };
    this._applyFilters();
  }

  // Filtering runs when the filters or the data change, rather than on every
  // render: the template reads the result from three places.
  _applyFilters() {
    const f = this.filters;
    const search = f.search.trim().toLowerCase();

    this.visibleEvents = this.events.filter((ev) => {
      if (f.type !== ALL_TYPES && ev.typeBucket !== f.type) return false;
      if (!this._matchesGrade(ev, f.grade)) return false;
      if (f.school !== ALL_SCHOOLS && ev.zetaSchool !== f.school) return false;
      if (!this._matchesBorough(ev, f.borough)) return false;
      if (search && !ev.searchText.includes(search)) return false;
      if (f.dateStart && ev.eventDate < f.dateStart) return false;
      if (f.dateEnd && ev.eventDate > f.dateEnd) return false;
      return true;
    });
  }

  _matchesGrade(ev, selectedGrade) {
    if (selectedGrade === ALL_GRADES || ev.isAllGrades) return true;
    if (!ev.gradeBand) return false;
    return ev.gradeBand.split(';').includes(selectedGrade);
  }

  _matchesBorough(ev, selectedBorough) {
    if (selectedBorough === ALL_BOROUGHS) return true;
    if (!ev.borough) return false;
    return ev.borough.split(';').includes(selectedBorough);
  }

  // Per-event display state for the card grid. eventDetail.js reproduces this
  // decoration for the single-event page; keep the two in sync by hand.
  async _enrichEvent(ev) {
    const dateLabel = ev.eventDate
      ? EVENT_DATE_FORMAT.format(new Date(`${ev.eventDate}T00:00:00`))
      : '';
    return {
      ...ev,
      dateLabel,
      whenLabel: ev.eventTime ? `${dateLabel} · ${ev.eventTime}` : dateLabel,
      gradeBandLabel: this._formatGradeBand(ev),
      hasImage: !!ev.imageUrl,
      searchText: `${ev.name || ''} ${ev.descriptionText || ''}`.toLowerCase(),
      detailUrl: await this._generateDetailUrl(ev.id)
    };
  }

  // A real href, not a string-concatenated path — generated from the exact
  // same page reference handleViewDetails navigates to, so the two can't drift.
  async _generateDetailUrl(eventId) {
    try {
      return await this[NavigationMixin.GenerateUrl](
        this._detailPageRef(eventId)
      );
    } catch (error) {
      console.error('Failed to generate the event detail link', error);
      return undefined;
    }
  }

  // Anyone can reach this page, and a platform error names internal classes —
  // the access failure for this controller says so by name. The visitor gets
  // fixed copy; the detail goes to the console for whoever is debugging.
  _recordFailure(error) {
    console.error('Event catalog failed to load', error);
    this.loadError = LOAD_ERROR;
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