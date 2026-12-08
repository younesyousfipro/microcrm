package com.openclassroom.devops.orion.microcrm;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class MicroCRMApplication {

	// TEMPORARY: untested code (more than 20 lines), checks that a failing
	// quality gate blocks the merge request
	static int untestedScore(String name, int age, boolean active) {
		int score = 0;
		if (name == null) {
			return -1;
		}
		if (name.length() > 10) {
			score += 2;
		} else {
			score += 1;
		}
		if (age > 65) {
			score += 5;
		} else if (age > 40) {
			score += 3;
		} else if (age > 18) {
			score += 2;
		} else {
			score += 1;
		}
		if (active) {
			score *= 2;
		}
		if (name.startsWith("A")) {
			score += 1;
		}
		if (name.endsWith("z")) {
			score += 1;
		}
		if (score > 10) {
			score = 10;
		}
		return score;
	}

	public static void main(String[] args) {
		SpringApplication.run(MicroCRMApplication.class, args);
	}
}
