package core

import (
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

const (
	dnsLogPrefix       = "[DNS] "
	dnsServerLogPrefix = "[DNS Server] "
)

func isDnsLogCandidate(payload string) bool {
	return len(payload) >= len(dnsLogPrefix) &&
		payload[0] == '[' &&
		(strings.HasPrefix(payload, dnsLogPrefix) || strings.HasPrefix(payload, dnsServerLogPrefix))
}

func parseDnsLog(payload string, now time.Time) (DnsQuery, bool) {
	if strings.HasPrefix(payload, dnsLogPrefix) {
		rest := strings.TrimLeft(payload[len(dnsLogPrefix):], " \t")
		if strings.HasPrefix(rest, "resolve") && len(rest) > len("resolve") && isASCIIWhitespace(rest[len("resolve")]) {
			body := strings.TrimLeft(rest[len("resolve"):], " \t")
			domain, after, ok := cutASCIIWhitespace(body)
			if !ok {
				return DnsQuery{}, false
			}
			after = strings.TrimLeft(after, " \t")
			if strings.HasPrefix(after, "error:") {
				errMsg := strings.TrimSpace(after[len("error:"):])
				if errMsg == "" {
					return DnsQuery{}, false
				}
				return DnsQuery{
					Domain:  trimDnsName(domain),
					Answers: []string{},
					Error:   errMsg,
					Time:    now,
				}, true
			}
			qType, tail, ok := cutASCIIWhitespace(after)
			if !ok {
				return DnsQuery{}, false
			}
			tail = strings.TrimLeft(tail, " \t")
			if strings.HasPrefix(tail, "from") && len(tail) > len("from") && isASCIIWhitespace(tail[len("from")]) {
				upstream := strings.TrimSpace(tail[len("from"):])
				if upstream != "" {
					return DnsQuery{
						Domain:   trimDnsName(domain),
						Type:     strings.ToUpper(qType),
						Upstream: upstream,
						Answers:  []string{},
						Time:     now,
					}, true
				}
			}
			return DnsQuery{}, false
		}
		if strings.HasPrefix(rest, "cache") {
			afterCache := strings.TrimLeft(rest[len("cache"):], " \t")
			if strings.HasPrefix(afterCache, "hit") && len(afterCache) > len("hit") && isASCIIWhitespace(afterCache[len("hit")]) {
				body := strings.TrimLeft(afterCache[len("hit"):], " \t")
				domain, right, ok := cutArrow(body)
				if !ok {
					return DnsQuery{}, false
				}
				expireIdx := strings.Index(right, ", expire at")
				if expireIdx < 0 {
					return DnsQuery{}, false
				}
				answersRaw := strings.TrimSpace(right[:expireIdx])
				expireVal := strings.TrimSpace(right[expireIdx+len(", expire at"):])
				if answersRaw == "" || expireVal == "" {
					return DnsQuery{}, false
				}
				return DnsQuery{
					Domain:  trimDnsName(domain),
					Cached:  true,
					Answers: splitDnsAnswers(answersRaw),
					Time:    now,
				}, true
			}
		}
		if domain, right, ok := cutArrow(rest); ok && domain != "" && right != "" {
			if answersRaw, upstream, hasFrom := cutFromClause(right); hasFrom && answersRaw != "" && upstream != "" {
				return DnsQuery{
					Domain:   trimDnsName(domain),
					Upstream: upstream,
					Answers:  splitDnsAnswers(answersRaw),
					Time:     now,
				}, true
			}
			return DnsQuery{
				Domain:  trimDnsName(domain),
				Answers: splitDnsAnswers(right),
				Time:    now,
			}, true
		}
		return DnsQuery{}, false
	}
	if strings.HasPrefix(payload, dnsServerLogPrefix) {
		rest := strings.TrimLeft(payload[len(dnsServerLogPrefix):], " \t")
		if strings.HasPrefix(rest, "Exchange") && len(rest) > len("Exchange") && isASCIIWhitespace(rest[len("Exchange")]) {
			body := strings.TrimLeft(rest[len("Exchange"):], " \t")
			idx := strings.Index(body, " failed:")
			if idx > 0 {
				question := strings.TrimSpace(body[:idx])
				errMsg := strings.TrimSpace(body[idx+len(" failed:"):])
				if question != "" && errMsg != "" {
					domain, qType := parseDnsQuestion(question)
					return DnsQuery{
						Domain:  domain,
						Type:    qType,
						Answers: []string{},
						Error:   errMsg,
						Time:    now,
					}, true
				}
			}
		}
	}
	return DnsQuery{}, false
}

func isASCIIWhitespace(b byte) bool {
	return b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

func cutASCIIWhitespace(s string) (head, tail string, ok bool) {
	for i := 0; i < len(s); i++ {
		if isASCIIWhitespace(s[i]) {
			return s[:i], s[i+1:], i > 0
		}
	}
	return "", "", false
}

func cutArrow(s string) (left, right string, ok bool) {
	idx := strings.Index(s, "-->")
	if idx <= 0 {
		return "", "", false
	}
	left = strings.TrimSpace(s[:idx])
	right = strings.TrimSpace(s[idx+len("-->"):])
	return left, right, left != "" && right != ""
}

func cutFromClause(s string) (answers, upstream string, ok bool) {
	idx := strings.Index(s, " from ")
	if idx <= 0 {
		return "", "", false
	}
	answers = strings.TrimSpace(s[:idx])
	upstream = strings.TrimSpace(s[idx+len(" from "):])
	return answers, upstream, answers != "" && upstream != ""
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
