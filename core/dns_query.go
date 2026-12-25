package core

import (
	"regexp"
	"strings"
	"time"
)

type DnsQuery struct {
	Domain    string    `json:"domain"`
	Type      string    `json:"type"`
	Initiator string    `json:"initiator"`
	Upstream  string    `json:"upstream,omitempty"`
	Cached    bool      `json:"cached,omitempty"`
	Answers   []string  `json:"answers"`
	Rcode     string    `json:"rcode,omitempty"`
	Error     string    `json:"error,omitempty"`
	Delay     int64     `json:"delay"`
	Time      time.Time `json:"time"`
}

var (
	dnsResolveLog      = regexp.MustCompile("^\\[DNS\\]\\s+resolve\\s+(\\S+)\\s+(\\S+)\\s+from\\s+(.+)$")
	dnsResolveErrorLog = regexp.MustCompile("^\\[DNS\\]\\s+resolve\\s+(\\S+)\\s+error:\\s+(.+)$")
	dnsResultLog       = regexp.MustCompile("^\\[DNS\\]\\s+(.+?)\\s+-->\\s+(.+?)\\s+from\\s+(.+)$")
	dnsResultNoSource  = regexp.MustCompile("^\\[DNS\\]\\s+(.+?)\\s+-->\\s+(.+)$")
	dnsCacheLog        = regexp.MustCompile("^\\[DNS\\]\\s+cache hit\\s+(.+?)\\s+-->\\s+(.+?),\\s+expire at\\s+(.+)$")
	dnsErrorLog        = regexp.MustCompile("^\\[DNS Server\\]\\s+Exchange\\s+(.+?)\\s+failed:\\s+(.+)$")
)

func isDnsLogCandidate(payload string) bool {
	return strings.HasPrefix(payload, "[DNS] ") || strings.HasPrefix(payload, "[DNS Server] ")
}

func parseDnsLog(payload string, now time.Time) (DnsQuery, bool) {
	if strings.HasPrefix(payload, "[DNS] ") {
		if match := dnsResolveErrorLog.FindStringSubmatch(payload); match != nil {
			return DnsQuery{
				Domain:  trimDnsName(match[1]),
				Answers: []string{},
				Error:   strings.TrimSpace(match[2]),
				Time:    now,
			}, true
		}
		if match := dnsResolveLog.FindStringSubmatch(payload); match != nil {
			return DnsQuery{
				Domain:   trimDnsName(match[1]),
				Type:     strings.ToUpper(match[2]),
				Upstream: strings.TrimSpace(match[3]),
				Answers:  []string{},
				Time:     now,
			}, true
		}
		if match := dnsResultLog.FindStringSubmatch(payload); match != nil {
			return DnsQuery{
				Domain:   trimDnsName(match[1]),
				Upstream: strings.TrimSpace(match[3]),
				Answers:  splitDnsAnswers(match[2]),
				Time:     now,
			}, true
		}
		if match := dnsCacheLog.FindStringSubmatch(payload); match != nil {
			return DnsQuery{
				Domain:  trimDnsName(match[1]),
				Cached:  true,
				Answers: splitDnsAnswers(match[2]),
				Time:    now,
			}, true
		}
		if match := dnsResultNoSource.FindStringSubmatch(payload); match != nil {
			return DnsQuery{
				Domain:  trimDnsName(match[1]),
				Answers: splitDnsAnswers(match[2]),
				Time:    now,
			}, true
		}
		return DnsQuery{}, false
	}
	if strings.HasPrefix(payload, "[DNS Server] ") {
		if match := dnsErrorLog.FindStringSubmatch(payload); match != nil {
			domain, qType := parseDnsQuestion(match[1])
			return DnsQuery{
				Domain:  domain,
				Type:    qType,
				Answers: []string{},
				Error:   strings.TrimSpace(match[2]),
				Time:    now,
			}, true
		}
	}
	return DnsQuery{}, false
}

func parseDnsQuestion(raw string) (domain, qType string) {
	cleaned := strings.TrimSpace(strings.TrimPrefix(strings.TrimSpace(raw), ";"))
	fields := strings.Fields(cleaned)
	if len(fields) == 0 {
		return "", ""
	}
	domain = trimDnsName(fields[0])
	if len(fields) >= 3 {
		qType = strings.ToUpper(fields[len(fields)-1])
	}
	return domain, qType
}

func trimDnsName(name string) string {
	return strings.TrimSuffix(strings.TrimSpace(name), ".")
}

func splitDnsAnswers(value string) []string {
	parts := strings.FieldsFunc(value, func(r rune) bool {
		return r == ',' || r == ';'
	})
	answers := make([]string, 0, len(parts))
	for _, part := range parts {
		part = strings.TrimSpace(part)
		if part != "" {
			answers = append(answers, trimDnsName(part))
		}
	}
	if answers == nil {
		return []string{}
	}
	return answers
}
