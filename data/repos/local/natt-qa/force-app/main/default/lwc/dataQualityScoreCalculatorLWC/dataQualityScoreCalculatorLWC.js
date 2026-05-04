import { CurrentPageReference } from 'lightning/navigation';
import { LightningElement, track, api, wire } from 'lwc';
import calculateScore from '@salesforce/apex/DataQualityScoreCalculatorController.calculateScore';

export default class DataQualityScoreCalculatorLWC extends LightningElement {
    @api recordId;
    @api showGaugeChart = false;
    booLoading = true;
    @track responseData = {};
    field = 'Data_Quality_Score__c';

    @wire(CurrentPageReference)
    getStateParameters(currentPageReference) {
        if (currentPageReference) {

            //console.log('FULL PAGE REF ::: ', JSON.stringify(currentPageReference));

            this.recordId = currentPageReference.attributes?.recordId;

            console.log('recordId from URL ::: ', this.recordId);

            if (this.recordId && this.showGaugeForObject()) {
                this.callServerForCalculation(this.recordId, this.field);
            } else {
                console.warn('recordId not found');
            }
        }
    }
    connectedCallback() {
        this.booLoading = true;
        //this.callServerForCalculation(this.recordId, this.field);
    }

    renderedCallback() {
        if (this.responseData && this.responseData.decNPSScoreForAccount !== undefined) {
        this.styleGauge(this.responseData.decNPSScoreForAccount);
    }
    }

    callServerForCalculation(recordId, fieldCalculate) {
        //console.log('field ::: ', fieldCalculate);
        //console.log('recordId ::: ', recordId);
        calculateScore({
            recordId: recordId,
            field: fieldCalculate
        }).then(result => {
            //console.log('result ::: ', result);
            this.responseData = result ? JSON.parse(result) : {};
            this.booLoading = false;
            this.styleGauge(this.responseData.decNPSScoreForAccount);
        }).catch(error => {
            //console.error('error in callServerForCalculation, details ::: ', error);
            this.booLoading = false;
        });
    }
    
    handleRefresh(event) {
        this.booLoading = true;
        this.callServerForCalculation(this.recordId, this.field);        
    }

    get hideScore() {
        return this.responseData.strMessage === 'No responses returned';
    }

    styleGauge(score) { 
        //console.log('Score--' + score);
        this.animateGauge(score / 100);
    }
    
    animateGauge(finalValue) {
        const startValue = 0;
        const duration = 1000; // Duration of the animation in milliseconds
        const startTime = performance.now();
        
        const animate = (currentTime) => {
            const elapsedTime = currentTime - startTime;
            const progress = Math.min(elapsedTime / duration, 1);
            const currentValue = startValue + (finalValue - startValue) * progress;
            this.setGaugeValue(currentValue);

            if (progress < 1) {
                requestAnimationFrame(animate);
            }
        };

        requestAnimationFrame(animate);
    }

    setGaugeValue(value) {        
        const finalScore = Math.round(value * 100);
        //console.log('finalScore ::: ', finalScore);
        const gaugeFill = this.template.querySelector(".gauge__fill");
        const gaugeCover = this.template.querySelector(".gauge__cover");

        const gaugeFillColor = this.fetchGaugeFillColor(finalScore);
        
        //console.log('gaugeFillColor ::: ', gaugeFillColor);
        //console.log('value ::: ', value);
        const valueForRotation = value;
        //console.log('valueForRotation ::: ', valueForRotation);

        if (gaugeFill) {
            gaugeFill.style.transform = `rotate(${(valueForRotation) / 2
            }turn)`;
            gaugeFill.style.background = gaugeFillColor;
            
        }

        if (gaugeCover) {
            gaugeCover.textContent = `${finalScore}`;
            gaugeCover.style.color = gaugeFillColor;
        }      
    }

    fetchGaugeFillColor(score) {
        if(score <= 25) {
            return 'red';   
        }else if ( score >= 26 && score <= 50) {
            return 'orange';
        }else if ( score >= 51 && score <= 75 ) {
            return '#FFC300';
        } else if ( score >= 76 ) {
            return 'green';
        }
    }

    get isSupportedObject() {
        return this.showGaugeForObject();
    }
    showGaugeForObject() {
        return this.recordId && (this.recordId.startsWith('001') || this.recordId.startsWith('003'));
    }
}