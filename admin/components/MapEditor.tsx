"use client";

import { useEffect, useMemo } from "react";
import { MapContainer, Marker, TileLayer, useMap, useMapEvents } from "react-leaflet";
import L, { type LatLngLiteral } from "leaflet";

import "leaflet/dist/leaflet.css";

type MapEditorProps = {
  latitude: number;
  longitude: number;
  onChange: (latitude: number, longitude: number) => void;
};

function ViewportSync({ center }: { center: LatLngLiteral }) {
  const map = useMap();
  useEffect(() => {
    map.setView(center, Math.max(map.getZoom(), 14), { animate: false });
  }, [center, map]);
  return null;
}

const markerIcon = L.divIcon({
  className: "map-marker",
  html: "",
  iconSize: [20, 20],
  iconAnchor: [10, 10]
});

function DraggableMarker({
  position,
  onChange
}: {
  position: LatLngLiteral;
  onChange: (latitude: number, longitude: number) => void;
}) {
  useMapEvents({
    click(event) {
      onChange(event.latlng.lat, event.latlng.lng);
    }
  });

  return (
    <Marker
      position={position}
      icon={markerIcon}
      draggable
      eventHandlers={{
        dragend(event) {
          const marker = event.target as L.Marker;
          const next = marker.getLatLng();
          onChange(next.lat, next.lng);
        }
      }}
    />
  );
}

export default function MapEditor({ latitude, longitude, onChange }: MapEditorProps) {
  const position = useMemo(() => ({ lat: latitude, lng: longitude }), [latitude, longitude]);

  return (
    <div className="map-editor" aria-label="摄像头坐标地图">
      <MapContainer center={position} zoom={14} scrollWheelZoom className="map-canvas">
        <TileLayer
          attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
          url="https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png"
        />
        <ViewportSync center={position} />
        <DraggableMarker position={position} onChange={onChange} />
      </MapContainer>
      <p className="map-hint">点击地图选择新位置</p>
    </div>
  );
}
