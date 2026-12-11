(function () {
    function record(kind, detail) {
        fetch('/diagnostic', {method:'POST', body:JSON.stringify({kind, detail:String(detail).slice(0,400), ms:Math.round(performance.now())}), keepalive:true}).catch(() => {});
    }
    for (const level of ['warn','error','log']) {
        const original = console[level];
        console[level] = function (...args) {
            const detail = args.map(String).join(' ');
            if (/webgl|shader|metal|renderer|texture|context|memory|fatal|abort|gpu/i.test(detail)) record(level, detail);
            return original.apply(this, args);
        };
    }
    addEventListener('webglcontextlost', e => record('loss', e.target.id + ' ' + (e.statusMessage || '')), true);
    addEventListener('error', e => {if (e.message) record('window-error', e.message);}, true);
    record('page', location.pathname);
})();
