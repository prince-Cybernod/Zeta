import { LightningElement, api } from 'lwc';

/**
 * Fills an event's image slot when it has no photograph: the category's tint
 * with its icon centred. Decorative — the card names its own category in text,
 * so announcing it here would say the same thing twice.
 */
export default class EventCategoryArt extends LightningElement {
  @api bucket;

  get isTour() {
    return this.bucket === 'TOUR';
  }

  get isWebinar() {
    return this.bucket === 'WEBINAR';
  }
}