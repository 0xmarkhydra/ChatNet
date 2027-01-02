package main

import (
	"reflect"
	"slices"
	"testing"
)

func TestNormalizeCreatePostDestinationPolicy(t *testing.T) {
	community, zero := int64(7), int64(0)
	empty := []string{}
	const topicError = "invalid topics: maximum 5 topics, 80 characters each"
	const visibilityError = "invalid post visibility or background"
	cases := []struct {
		name       string
		topics     []string
		legacy     string
		visibility string
		background string
		community  *int64
		want       createPostDestination
		wantErr    string
	}{
		{name: "default public", want: createPostDestination{empty, empty, "public"}},
		{name: "legacy topic", legacy: "# Travel", want: createPostDestination{[]string{"Travel"}, []string{"travel"}, "public"}},
		{name: "explicit empty ignores legacy", topics: empty, legacy: "Travel", visibility: "friends", want: createPostDestination{empty, empty, "friends"}},
		{name: "explicit topics ignore legacy", topics: []string{" # Travel ", "travel", "Food"}, legacy: "Old", background: "blue", want: createPostDestination{[]string{"Travel", "Food"}, []string{"travel", "food"}, "public"}},
		{name: "private personal post", visibility: "private", background: "night", want: createPostDestination{empty, empty, "private"}},
		{name: "community defaults to private", community: &community, want: createPostDestination{empty, empty, "private"}},
		{name: "community friends input remains private", visibility: "friends", community: &community, want: createPostDestination{empty, empty, "private"}},
		{name: "topic with community", topics: []string{"Travel"}, community: &community, wantErr: topicError},
		{name: "legacy topic with community", legacy: "Travel", community: &community, wantErr: topicError},
		{name: "topic requires public", topics: []string{"Travel"}, visibility: "friends", wantErr: "topic posts must be public"},
		{name: "zero community", community: &zero, wantErr: "invalid community id"},
		{name: "invalid visibility", visibility: "unknown", wantErr: visibilityError},
		{name: "invalid background", background: "unknown", wantErr: visibilityError},
		{name: "invalid topic", topics: []string{"##"}, wantErr: topicError},
		{name: "six topics", topics: []string{"1", "2", "3", "4", "5", "6"}, wantErr: topicError},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			before := slices.Clone(tc.topics)
			got, err := normalizeCreatePostDestination(tc.topics, tc.legacy, tc.visibility, tc.background, tc.community)
			if tc.wantErr != "" {
				if err == nil || err.Error() != tc.wantErr || !reflect.DeepEqual(got, createPostDestination{}) {
					t.Fatalf("expected rejected destination: got %+v, %v", got, err)
				}
			} else if err != nil || !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("destination=%+v error=%v, want %+v", got, err, tc.want)
			}
			if !reflect.DeepEqual(tc.topics, before) {
				t.Fatal("input topics changed")
			}
		})
	}
}
