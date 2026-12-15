import { LightningElement, api } from 'lwc';

/**
 * The small line glyph that sits beside an event's category label. Decorative:
 * the label next to it carries the meaning.
 */
export default class EventTypeIcon extends LightningElement {
  @api bucket;

  get isTour() {
    return this.bucket === 'TOUR';
  }

  get isWebinar() {
    return this.bucket === 'WEBINAR';
  }
}