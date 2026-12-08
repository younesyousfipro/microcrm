package com.openclassroom.devops.orion.microcrm;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class MicroCRMApplication {

	// TEMPORARY: checks that a failing quality gate blocks the merge request
	private static final String DB_PASSWORD = "admin123";

	public static void main(String[] args) {
		SpringApplication.run(MicroCRMApplication.class, args);
	}
}
