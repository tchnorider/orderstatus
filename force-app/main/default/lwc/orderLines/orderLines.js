import { LightningElement, api } from 'lwc';
import getLines from '@salesforce/apex/OrderLinesController.getLines';

export default class OrderLines extends LightningElement {
    @api recordId;
    lines;
    error;
    loaded = false;

    renderedCallback() {
        if (this.loaded || !this.recordId) {
            return;
        }
        this.loaded = true;
        getLines({ orderId: this.recordId })
            .then((rows) => {
                this.lines = rows;
                this.error = undefined;
            })
            .catch((err) => {
                this.lines = undefined;
                this.error = err && err.body && err.body.message ? err.body.message : 'Orders could not be read.';
            });
    }

    get hasLines() {
        return this.lines && this.lines.length > 0;
    }

    get empty() {
        return this.lines && this.lines.length === 0 && !this.error;
    }
}
