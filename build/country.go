package geoip

import (
    _ "embed"
    "net"
    "fmt"
    "github.com/oschwald/maxminddb-golang"
)

//go:embed dbip-country.mmdb
var database []byte

type MaxMindGeoIPService struct { db *maxminddb.Reader }

func NewMaxMindGeoIPService() (*MaxMindGeoIPService,error) {
    db,err:=maxminddb.FromBytes(database)
    if err!=nil { return nil,err }
    return &MaxMindGeoIPService{db},nil
}
func (s *MaxMindGeoIPService) Name() string {return "DB-IP Lite (local)"}
func (s *MaxMindGeoIPService) Close() error {return s.db.Close()}
func (s *MaxMindGeoIPService) UpdateDatabase() error {
    return fmt.Errorf("offline database is updated with the server release")
}
func (s *MaxMindGeoIPService) GetGeoInfo(ip net.IP)(*GeoInfo,error) {
    var r struct {
        Country struct {
            ISOCode string `maxminddb:"iso_code"`
            Names map[string]string `maxminddb:"names"`
        } `maxminddb:"country"`
    }
    if err:=s.db.Lookup(ip,&r);err!=nil {return nil,err}
    name:=r.Country.Names["en"]
    if name=="" {name=r.Country.ISOCode}
    return &GeoInfo{ISOCode:r.Country.ISOCode,Name:name},nil
}
