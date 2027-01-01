/* Karte der Lesestatistik. Erwartet Leaflet (L) und ein <div id="map">. */
/* Kacheln von tile.openstreetmap.org: https://operations.osmfoundation.org/policies/tiles/ */
function drawStatsMap(data) {
	var map = L.map('map');
	L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
		maxZoom: 19,
		attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
	}).addTo(map);
	// Ortsnamen und Seiten stammen vom Nutzer bzw. aus dem Netz: nie als HTML einsetzen.
	function text(value, tag) {
		var element = document.createElement(tag || 'span');
		element.textContent = value;
		return element;
	}
	var bounds = L.latLngBounds([]);
	data.named.forEach(function (place) {
		// Den ganzen Umkreis in den Ausschnitt nehmen, nicht nur den Mittelpunkt.
		bounds.extend(L.latLng(place.lat, place.lon).toBounds(2 * place.radius));
		L.circle([place.lat, place.lon], { radius: place.radius, color: '#f47230', fillOpacity: 0.12 })
			.bindTooltip(text(place.name)).addTo(map);
	});
	var most = data.spots.reduce(function (max, spot) { return Math.max(max, spot.total); }, 1);
	data.spots.forEach(function (spot) {
		var popup = document.createElement('div');
		popup.append(text(spot.title, 'strong'), text(spot.detail, 'div'));
		// Fläche wächst mit der Anzahl.
		L.circleMarker([spot.lat, spot.lon], { radius: 6 + 12 * Math.sqrt(spot.total / most), color: '#257de0', fillOpacity: 0.5 })
			.bindPopup(popup).addTo(map);
		bounds.extend([spot.lat, spot.lon]);
	});
	if (bounds.isValid()) {
		map.fitBounds(bounds, { padding: [24, 24], maxZoom: 16 });
	} else {
		map.setView([51, 10], 5);
	}
}
