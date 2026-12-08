import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import attachEventImage from '@salesforce/apex/CampaignEventImageUploadController.attachEventImage';

const ACCEPTED_FORMATS = ['.png', '.jpg', '.jpeg', '.gif'];

export default class CampaignEventImageUpload extends LightningElement {
    @api recordId;

    acceptedFormats = ACCEPTED_FORMATS;
    isUploading = false;

    handleUploadFinished(event) {
        const [file] = event.detail.files;
        if (!file) {
            return;
        }

        this.isUploading = true;
        attachEventImage({ campaignId: this.recordId, contentDocumentId: file.documentId })
            .then(() => {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'Event image attached',
                        message: 'The uploaded image is now this campaign’s event image.',
                        variant: 'success'
                    })
                );
            })
            .catch((error) => {
                this.dispatchEvent(
                    new ShowToastEvent({
                        title: 'Could not attach event image',
                        message: error?.body?.message ?? error?.message ?? 'Unknown error',
                        variant: 'error'
                    })
                );
            })
            .finally(() => {
                this.isUploading = false;
            });
    }
}